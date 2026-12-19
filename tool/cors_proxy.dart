// Local CORS proxy for the Chrome preview. Browsers refuse cross-site reads
// of DCInside and Arca Live, so on the web `Fetcher` and the image widgets
// call http://127.0.0.1:47817/?url=<target>&referer=<optional> instead.
//
// Run: dart run tool/cors_proxy.dart
//
// Only allow-listed hosts are forwarded (see `proxyAllowed`) and the server
// listens on loopback only.
import 'dart:io';

import 'package:articlereader/core/net.dart';

Future<void> main() async {
  final client = HttpClient()
    ..userAgent = kUserAgent
    ..connectionTimeout = const Duration(seconds: 10);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, kWebProxyPort);
  stdout.writeln('CORS proxy listening on http://127.0.0.1:$kWebProxyPort');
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

    // Follows redirects itself; report where it ended so the app can tell
    // /mgallery/ from /board/ (see Sources._dcList).
    var finalUrl = target;
    for (final r in upRes.redirects) {
      finalUrl = finalUrl.resolveUri(r.location);
    }
    res.statusCode = upRes.statusCode;
    res.headers.set(kFinalUrlHeader, finalUrl.toString());
    final type = upRes.headers.contentType;
    if (type != null) res.headers.contentType = type;
    await res.addStream(upRes);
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
