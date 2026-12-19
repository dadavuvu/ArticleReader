@Tags(['live'])
library;

import 'package:articlereader/core/fetcher.dart';
import 'package:articlereader/core/models.dart';
import 'package:articlereader/core/sites.dart';
import 'package:flutter_test/flutter_test.dart';

/// Hits the real sites. Run with `flutter test --tags live`.
void main() {
  // No TestWidgetsFlutterBinding here: it replaces HttpClient and answers 400.
  test('DC: list then article through the real fetcher', () async {
    final page = await Sources.list(Site.dc, 'programming', 1);
    expect(page.rows, isNotEmpty);
    final article = await Sources.article(Site.dc, 'programming', page.rows.first.articleNo);
    expect(article.title, isNotEmpty);
    expect(article.blocks, isNotEmpty);
  });

  test('DC: page 2 is a different page from page 1', () async {
    final a = {...(await Sources.list(Site.dc, 'programming', 1)).rows.map((r) => r.articleNo)};
    final b = {...(await Sources.list(Site.dc, 'programming', 2)).rows.map((r) => r.articleNo)};
    // New posts can push a few rows across the page boundary between requests.
    expect(b, isNotEmpty);
    expect(a.intersection(b).length, lessThan(a.length ~/ 2));
  });

  test('DC minor gallery keeps the /mgallery/ path and paging', () async {
    final a = {...(await Sources.list(Site.dc, 'chatgpt', 1)).rows.map((r) => r.articleNo)};
    final b = {...(await Sources.list(Site.dc, 'chatgpt', 2)).rows.map((r) => r.articleNo)};
    expect(a, isNotEmpty);
    expect(b, isNotEmpty);
    expect(a.intersection(b).length, lessThan(a.length ~/ 2));
  });

  test('Arca: list then article through the real fetcher', () async {
    try {
      final page = await Sources.list(Site.arca, 'breaking', 1);
      expect(page.rows, isNotEmpty);
      final article = await Sources.article(Site.arca, 'breaking', page.rows.first.articleNo);
      expect(article.title, isNotEmpty);
      expect(article.blocks, isNotEmpty);
    } on AssertionError catch (e) {
      // Arca answers dio with a Cloudflare challenge. The fallback needs a
      // real WebView, which `flutter test` does not have. Verify on a device.
      markTestSkipped('Arca needs the WebView fallback (device only): ${e.message}');
    }
  });

  test('missing gallery gives a ScrapeException code, not a crash', () async {
    await expectLater(
      Sources.list(Site.dc, 'zzzz_no_such_gallery_9f3k', 1),
      throwsA(isA<ScrapeException>()),
    );
  });

  test('missing article gives a ScrapeException code', () async {
    await expectLater(
      Sources.article(Site.dc, 'programming', '1'),
      throwsA(isA<ScrapeException>()),
    );
  });

  test('Fetcher retries then reports a network code', () async {
    await expectLater(
      Fetcher.instance.html('https://nonexistent.invalid/'),
      throwsA(isA<ScrapeException>()),
    );
  });
}
