// Local CORS proxy for the Chrome preview. Browsers refuse cross-site reads
// of DCInside and Arca Live, so on the web `Fetcher` and the image widgets
// call http://127.0.0.1:47817/?url=<target>&referer=<optional> instead.
//
// Run: dart run tool/cors_proxy.dart
//
// Only allow-listed hosts are forwarded (see `proxyAllowed`) and the server
// listens on loopback only.
//
// Cloudflare challenges this proxy's HTTP client by its TLS fingerprint (Arca
// Live does). A challenged page is loaded instead in a headless Chrome driven
// by puppeteer, which solves the challenge; the proxy sends the page once it
// is past it. Chrome keeps a profile in .dart_tool/cors_proxy_chrome, so a
// passed check lasts across runs. Chrome is found like `flutter run -d chrome`
// finds it (CHROME_EXECUTABLE, then the usual install paths); puppeteer never
// downloads one.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:articlereader/core/net.dart';
import 'package:puppeteer/puppeteer.dart';

Future<void> main() async {
  final client = HttpClient()
    ..userAgent = kUserAgent
    ..connectionTimeout = const Duration(seconds: 10);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, kWebProxyPort);
  stdout.writeln('CORS proxy listening on http://127.0.0.1:$kWebProxyPort');
  // Ctrl+C: close the headless Chrome too.
  ProcessSignal.sigint.watch().listen((_) async {
    await _chrome?.close().catchError((_) {});
    exit(0);
  });
  await for (final req in server) {
    _handle(client, req);
  }
}

Future<void> _handle(HttpClient client, HttpRequest req) async {
  final res = req.response;
  res.headers
    ..set('access-control-allow-origin', '*')
    ..set('access-control-expose-headers', kFinalUrlHeader);
  try {
    if (req.method == 'OPTIONS') {
      res.headers
        ..set('access-control-allow-methods', 'GET')
        ..set('access-control-allow-headers', '*');
      res.statusCode = HttpStatus.noContent;
      return;
    }
    final target = Uri.tryParse(req.uri.queryParameters['url'] ?? '');
    if (req.method != 'GET' || target == null || !proxyAllowed(target)) {
      res.statusCode = HttpStatus.forbidden;
      res.write('host not allowed');
      return;
    }
    final up = await client.getUrl(target);
    up.headers
      ..set('accept', req.headers.value('accept') ?? 'text/html,application/xhtml+xml,*/*')
      ..set('accept-language', 'ko-KR,ko;q=0.9');
    final referer = req.uri.queryParameters['referer'];
    if (referer != null) up.headers.set('referer', referer);
    final upRes = await up.close().timeout(const Duration(seconds: 20));
    final body = await upRes.fold(BytesBuilder(copy: false), (b, d) => b..add(d)).then((b) => b.takeBytes());

    // Follows redirects itself; report where it ended so the app can tell
    // /mgallery/ from /board/ (see Sources._dcList).
    var finalUrl = target;
    for (final r in upRes.redirects) {
      finalUrl = finalUrl.resolveUri(r.location);
    }
    final type = upRes.headers.contentType;
    // Challenge pages are HTML; an image refused by the CDN is passed on as is.
    if (type?.mimeType == 'text/html' &&
        looksLikeChallenge(upRes.statusCode, utf8.decode(body, allowMalformed: true))) {
      stdout.writeln('${upRes.statusCode} $target: bot check, solving in headless Chrome');
      final (html, url) = await _viaBrowser(target, referer);
      res.statusCode = HttpStatus.ok;
      res.headers
        ..set(kFinalUrlHeader, url.toString())
        ..contentType = ContentType.html;
      res.write(html);
      stdout.writeln('200 $target (Chrome)');
      return;
    }
    res.statusCode = upRes.statusCode;
    res.headers.set(kFinalUrlHeader, finalUrl.toString());
    if (type != null) res.headers.contentType = type;
    res.add(body);
    stdout.writeln('${upRes.statusCode} $target');
  } catch (e) {
    stderr.writeln('ERR ${req.uri}: $e');
    try {
      res.statusCode = HttpStatus.badGateway;
      res.write('$e');
    } catch (_) {
      // Headers already sent; just close.
    }
  } finally {
    await res.close();
  }
}

/// How long a page may stay on the check before the proxy gives up (502).
const _checkTimeout = Duration(seconds: 45);

Browser? _chrome;

/// User agent of [_chrome] without "HeadlessChrome", which Cloudflare refuses.
late String _chromeUa;

/// Pages load one at a time, so a check is solved once and the next page
/// reuses its cookie.
Future<void> _queue = Future.value();

/// The page at [target] from Chrome once it is past the bot check, and the
/// URL it ended on.
Future<(String, Uri)> _viaBrowser(Uri target, String? referer) {
  final run = _queue.then((_) => _load(target, referer));
  _queue = run.then((_) {}, onError: (_) {});
  return run;
}

Future<(String, Uri)> _load(Uri target, String? referer) async {
  final page = await (await _browser()).newPage();
  try {
    await page.setUserAgent(_chromeUa);
    await page.goto(target.toString(), referrer: referer, wait: Until.domContentLoaded, timeout: _checkTimeout);
    final deadline = DateTime.now().add(_checkTimeout);
    while (true) {
      String? html;
      try {
        html = await page.content;
      } catch (_) {
        // Mid-navigation: the check reloads the page when it passes.
      }
      if (html != null && !isChallengePage(html)) return (html, Uri.parse(page.mainFrame.url));
      if (DateTime.now().isAfter(deadline)) throw TimeoutException('bot check not passed', _checkTimeout);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  } finally {
    await page.close().catchError((_) {});
  }
}

/// The shared headless Chrome, started on first use and again if it died.
Future<Browser> _browser() async {
  final open = _chrome;
  if (open != null && open.isConnected) return open;
  final exe = _chromePath();
  if (exe == null) throw StateError('Chrome not found; set CHROME_EXECUTABLE');
  final chrome = await puppeteer.launch(
    executablePath: exe,
    headless: true,
    userDataDir: '.dart_tool/cors_proxy_chrome',
    // Without these, navigator.webdriver is true and Cloudflare refuses.
    ignoreDefaultArgs: ['--enable-automation'],
    args: ['--disable-blink-features=AutomationControlled', '--window-size=1280,900'],
  );
  _chromeUa = (await chrome.userAgent).replaceAll('HeadlessChrome', 'Chrome');
  return _chrome = chrome;
}

String? _chromePath() {
  final env = Platform.environment;
  final candidates = [
    ?env['CHROME_EXECUTABLE'],
    if (Platform.isWindows)
      for (final base in [env['PROGRAMFILES'], env['PROGRAMFILES(X86)'], env['LOCALAPPDATA']])
        if (base != null) '$base\\Google\\Chrome\\Application\\chrome.exe',
    if (Platform.isMacOS) '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    if (Platform.isLinux) ...['/usr/bin/google-chrome', '/usr/bin/chromium', '/usr/bin/chromium-browser'],
  ];
  for (final c in candidates) {
    if (File(c).existsSync()) return c;
  }
  return null;
}
