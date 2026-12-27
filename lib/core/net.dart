/// Network constants shared by the app and `tool/cors_proxy.dart`. Pure Dart
/// (no Flutter import) so the proxy can run with `dart run`.
library;

/// Same string for dio, the WebView and the preview proxy: Cloudflare binds
/// `cf_clearance` cookies to the user agent.
// Desktop UA on purpose: DCInside serves a different (mobile) layout to
// mobile UAs and the parsers target the desktop markup.
const kUserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';

/// True when compiled for the browser (Chrome preview).
const kWeb = bool.fromEnvironment('dart.library.js_interop');

/// Port of `tool/cors_proxy.dart`. Browsers block cross-site reads (CORS), so
/// in the Chrome preview every site request goes through this local proxy.
const kWebProxyPort = 47817;

/// Response header in which the proxy reports the URL after redirects.
const kFinalUrlHeader = 'x-final-url';

/// Hosts the proxy forwards to. Anything else is refused, so it is not an
/// open proxy.
bool proxyAllowed(Uri uri) {
  if (uri.scheme != 'https' && uri.scheme != 'http') return false;
  final h = uri.host;
  bool under(String d) => h == d || h.endsWith('.$d');
  return under('dcinside.com') || under('dcinside.co.kr') || under('arca.live') || under('namu.la');
}

/// [url] routed through the preview proxy on the web, unchanged on Android.
/// [referer] is sent upstream; image CDNs refuse requests without it.
String webProxied(String url, {String? referer}) {
  if (!kWeb) return url;
  return Uri(scheme: 'http', host: '127.0.0.1', port: kWebProxyPort, path: '/', queryParameters: {
    'url': url,
    'referer': ?referer,
  }).toString();
}

/// Any bot check, on any site: a challenge page whatever its status, or a
/// refusal (403, 429) whatever its markup. On Android such pages go to the
/// WebView (`Fetcher`), in the Chrome preview to a real Chrome
/// (`tool/cors_proxy.dart`).
bool looksLikeChallenge(int status, String body) => status == 403 || status == 429 || isChallengePage(body);

/// Cloudflare's interstitial. Its `orchestrate/chl_page` script and
/// `_cf_chl_opt` only appear on challenge pages; normal pages may load other
/// `/cdn-cgi/` scripts, so those alone do not count. Neither does `cf-chl`:
/// a Turnstile widget inside a normal page (Arca's comment form) adds an
/// input with the id `cf-chl-widget-…`.
bool isChallengePage(String body) =>
    body.contains('_cf_chl_opt') ||
    body.contains('/orchestrate/chl_page/') ||
    body.contains('id="challenge-error-text"') ||
    body.contains('cf-please-wait') ||
    body.contains('<title>Just a moment...</title>');
