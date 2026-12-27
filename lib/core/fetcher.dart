import 'dart:io' as io;

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'models.dart';
import 'net.dart';

export 'net.dart' show kUserAgent, looksLikeChallenge, isChallengePage;

/// Cookie handling that never fails a request. dio_cookie_manager rejects the
/// whole response when one Set-Cookie is malformed, and DCInside sends
/// `Expires=0`, which made every DC request fail.
class SafeCookies extends Interceptor {
  SafeCookies(this._jar);
  final CookieJar _jar;

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    try {
      final cookies = await _jar.loadForRequest(options.uri);
      if (cookies.isNotEmpty) {
        options.headers['Cookie'] = cookies.map((c) => '${c.name}=${c.value}').join('; ');
      }
    } catch (_) {
      // Request goes out without cookies.
    }
    handler.next(options);
  }

  @override
  Future<void> onResponse(Response response, ResponseInterceptorHandler handler) async {
    final values = response.headers['set-cookie'] ?? const <String>[];
    final cookies = <io.Cookie>[];
    for (final v in values) {
      try {
        cookies.add(io.Cookie.fromSetCookieValue(v));
      } catch (_) {
        // Skip the malformed cookie, keep the rest.
      }
    }
    if (cookies.isNotEmpty) {
      try {
        await _jar.saveFromResponse(response.requestOptions.uri, cookies);
      } catch (_) {}
    }
    handler.next(response);
  }
}

/// Single place that downloads HTML. Plain dio request first; if the answer
/// is a Cloudflare challenge, the page is loaded in a hidden WebView instead,
/// and that host stays on the WebView for the rest of the session.
///
/// In the Chrome preview ([kWeb]) requests go through `tool/cors_proxy.dart`
/// because the browser blocks cross-site reads. The proxy solves bot checks
/// itself, in a headless Chrome.
class Fetcher {
  Fetcher._() {
    _dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      // In the preview the proxy may be solving a bot check in headless
      // Chrome (up to 45 s, see tool/cors_proxy.dart).
      receiveTimeout: kWeb ? const Duration(seconds: 60) : const Duration(seconds: 15),
      responseType: ResponseType.plain,
      validateStatus: (_) => true,
      // The browser forbids these headers, and custom ones would force a CORS
      // preflight; the preview proxy sets them upstream instead.
      headers: kWeb
          ? null
          : {
              'User-Agent': kUserAgent,
              'Accept': 'text/html,application/xhtml+xml',
              'Accept-Language': 'ko-KR,ko;q=0.9',
            },
    ))
      ..interceptors.add(SafeCookies(_jar));
  }

  static final Fetcher instance = Fetcher._();

  static const _attempts = 3;
  /// How long the hidden WebView may take before the user is asked.
  static const _challengeTimeout = Duration(seconds: 15);

  /// How long the hidden WebView may take to load a page that shows no check.
  static const _loadTimeout = Duration(seconds: 30);

  final CookieJar _jar = CookieJar();
  late final Dio _dio;

  /// Hosts that answered dio with a challenge. They would again: Cloudflare
  /// judges dio by its TLS fingerprint, not by cookies.
  final _webViewHosts = <String>{};

  /// Shows [uri] in a visible WebView so the user can pass a check the hidden
  /// one could not (an interactive Turnstile). Returns the page once it is no
  /// longer a challenge, or null if the user gave up. Set by the UI.
  Future<(String, Uri)?> Function(Uri uri)? onManualChallenge;

  /// Hosts whose check the hidden WebView could not pass, until the user
  /// passes one by hand. Their next fetch (다시 시도) shows the check as soon as
  /// the hidden WebView meets it, and not at all if the page loads normally.
  final _manualHosts = <String>{};

  /// The visible check in progress; there is only ever one on screen.
  Future<(String, Uri)?>? _manual;

  /// Returns the response body, or throws [ScrapeException].
  Future<String> html(String url) async => (await fetch(url)).$1;

  /// Like [html], and also returns the final URI after redirects.
  Future<(String, Uri)> fetch(String url) async {
    final uri = Uri.parse(url);
    if (!kWeb && _webViewHosts.contains(uri.host)) return _viaWebView(uri);
    for (var attempt = 1;; attempt++) {
      try {
        final res = await _dio.getUri<String>(kWeb ? Uri.parse(webProxied(url)) : uri);
        final status = res.statusCode ?? 0;
        final body = res.data ?? '';
        if (looksLikeChallenge(status, body)) {
          if (kWeb) throw const ScrapeException('CHALLENGE_FAILED');
          _webViewHosts.add(uri.host);
          return await _viaWebView(uri);
        }
        if (status == 404) throw const ScrapeException('HTTP_404');
        if (status >= 500 && attempt < _attempts) {
          await _backoff(attempt);
          continue;
        }
        if (status < 200 || status >= 300) throw ScrapeException('HTTP_$status');
        final finalUrl = res.headers.value(kFinalUrlHeader);
        return (body, kWeb && finalUrl != null ? Uri.parse(finalUrl) : res.realUri);
      } on DioException catch (e) {
        if (kWeb && e.type == DioExceptionType.connectionError) throw const ScrapeException('WEB_PROXY_DOWN');
        if (attempt >= _attempts) throw ScrapeException(_codeOf(e), '${e.error ?? e.message}');
        await _backoff(attempt);
      }
    }
  }

  static Future<void> _backoff(int attempt) => Future.delayed(Duration(milliseconds: 500 * attempt));

  static String _codeOf(DioException e) => switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.sendTimeout =>
          'TIMEOUT',
        _ => 'NETWORK',
      };

  /// Loads [uri] in a hidden WebView and returns the page once it is no
  /// longer a challenge. Cloudflare challenges dio by its TLS fingerprint, so
  /// a `cf_clearance` copied from the WebView does not help dio; the WebView
  /// fetches the page itself, and later visits reuse its own cookies (all
  /// WebViews share one cookie store, so a check passed by hand counts too).
  ///
  /// If the hidden WebView does not get past the check, the user is shown it
  /// ([onManualChallenge]).
  Future<(String, Uri)> _viaWebView(Uri uri) async {
    final page = await _headless(uri);
    if (page != null) {
      _manualHosts.remove(uri.host);
      return page;
    }
    _manualHosts.add(uri.host);
    final ask = onManualChallenge;
    if (ask == null) throw const ScrapeException('CHALLENGE_FAILED');
    // Another request may be showing the check. Its result is another page,
    // but its cookies may let this one through; if not, this one asks too.
    for (var pending = _manual; pending != null; pending = _manual) {
      if (await pending == null) throw const ScrapeException('CHALLENGE_FAILED'); // user gave up
      final page = await _headless(uri);
      if (page != null) return page;
    }
    final manual = _manual = ask(uri);
    try {
      final page = await manual ?? (throw const ScrapeException('CHALLENGE_FAILED'));
      _manualHosts.remove(uri.host); // its cookies let the hidden WebView in
      return page;
    } finally {
      _manual = null;
    }
  }

  /// The page from a hidden WebView, or null if the user has to pass a check:
  /// it was still a challenge after [_challengeTimeout] (at once for
  /// [_manualHosts]), or the WebView failed. A page that is only slow or
  /// unreachable throws instead, because there is no check to show.
  Future<(String, Uri)?> _headless(Uri uri) async {
    final view = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri.uri(uri)),
      initialSettings: InAppWebViewSettings(
        userAgent: webViewUserAgent(uri),
      ),
    );
    final waited = Stopwatch()..start();
    try {
      await view.run();
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        (String, Uri)? page;
        final c = view.webViewController;
        if (c != null) {
          try {
            page = await _document(c);
          } catch (_) {
            // Page mid-navigation (the challenge reloads it); try again.
          }
        }
        if (page != null) {
          if (page.$2.scheme == 'chrome-error') throw const ScrapeException('NETWORK');
          if (!isChallengePage(page.$1)) return page;
          if (_manualHosts.contains(uri.host) || waited.elapsed > _challengeTimeout) return null;
        } else if (waited.elapsed > _loadTimeout) {
          throw const ScrapeException('TIMEOUT');
        }
      }
    } on ScrapeException {
      rethrow;
    } catch (_) {
      return null; // the visible WebView may still work
    } finally {
      try {
        await view.dispose();
      } catch (_) {}
    }
  }

  /// The page in [c] once it has loaded and is not a challenge, else null.
  static Future<(String, Uri)?> passedPage(InAppWebViewController c) async {
    final page = await _document(c);
    if (page == null || !page.$2.scheme.startsWith('http') || isChallengePage(page.$1)) return null;
    return page;
  }

  /// The document in [c] once its HTML is parsed, else null. Does not wait for
  /// images and ads (`isLoading`): they can take longer than the whole
  /// timeout. One script reads everything, so the URL and the HTML always
  /// belong to the same document.
  static Future<(String, Uri)?> _document(InAppWebViewController c) async {
    final r = await c.evaluateJavascript(
      source: '[document.readyState, location.href, document.documentElement.outerHTML]',
    );
    if (r is! List || r.length != 3 || r[0] == 'loading') return null;
    final url = Uri.parse(r[1] as String);
    return url.scheme == 'about' ? null : (r[2] as String, url); // about:blank: not navigated yet
  }

  /// DC serves other markup to mobile user agents (see kUserAgent). Other
  /// sites keep the WebView's own user agent (null): Turnstile compares the
  /// UA string with client hints and the JS engine, and a desktop string on
  /// Android WebView fails that check.
  static String? webViewUserAgent(Uri uri) => uri.host.endsWith('dcinside.com') ? kUserAgent : null;
}
