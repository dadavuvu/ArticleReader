import 'dart:convert';
import 'dart:io';

import 'package:articlereader/core/backup.dart';
import 'package:articlereader/core/models.dart';
import 'package:articlereader/core/net.dart';
import 'package:articlereader/core/paginator.dart';
import 'package:articlereader/core/sites.dart';
import 'package:articlereader/core/store.dart';
import 'package:articlereader/core/updater.dart';
import 'package:dio/dio.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

String textOf(List<Block> blocks) => blocks
    .whereType<ParaBlock>()
    .map((b) => b.runs.map((r) => r.text).join())
    .join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('preview proxy forwards only the scraped sites', () {
    expect(proxyAllowed(Uri.parse('https://gall.dcinside.com/board/lists/?id=x')), isTrue);
    expect(proxyAllowed(Uri.parse('https://dcimg5.dcinside.co.kr/a.jpg')), isTrue);
    expect(proxyAllowed(Uri.parse('https://arca.live/b/x')), isTrue);
    expect(proxyAllowed(Uri.parse('https://ac.namu.la/a.png')), isTrue);
    expect(proxyAllowed(Uri.parse('https://evil-dcinside.com/')), isFalse);
    expect(proxyAllowed(Uri.parse('https://example.com/?u=dcinside.com')), isFalse);
    expect(proxyAllowed(Uri.parse('file:///etc/passwd')), isFalse);
    expect(webProxied('https://arca.live/b/x'), 'https://arca.live/b/x', reason: 'unchanged off the web');
  });

  group('DC parser', () {
    test('list rows have number, title, author and notices are skipped', () {
      final page = Sources.parseDcList(fixture('dc_list.html'));
      expect(page.name, isNotEmpty);
      expect(page.rows.length, greaterThan(10));
      for (final r in page.rows) {
        expect(int.tryParse(r.articleNo), isNotNull, reason: 'articleNo ${r.articleNo}');
        expect(r.title, isNotEmpty);
      }
      expect({for (final r in page.rows) r.articleNo}.length, page.rows.length, reason: 'unique numbers');
    });

    test('article has title and body text', () {
      final a = Sources.parseDcArticle(fixture('dc_article.html'));
      expect(a.title, isNotEmpty);
      expect(a.blocks, isNotEmpty);
    });

    test('article body has no script text', () {
      final a = Sources.parseDcArticle(fixture('dc_article.html'));
      expect(textOf(a.blocks), isNot(contains('function(')));
    });

    test('article body is .write_div only, without the video tip', () {
      final text = textOf(Sources.parseDcArticle(fixture('dc_article.html')).blocks);
      expect(text, isNot(contains('음소거')), reason: 'tip_video sits outside .write_div');
    });

    test('link previews and the spoiler banner are dropped', () {
      const html = '''
<div class="title_subject">제목</div>
<div class="writing_view_box">
  <div class="tip_box2">동영상 안내</div>
  <div class="write_div">
    <div id="spoiler_warning">스포일러 주의</div>
    <p>본문 문장</p>
    <div class="og-div"><a href="https://example.com">미리보기 카드</a></div>
  </div>
</div>''';
      final text = textOf(Sources.parseDcArticle(html).blocks);
      expect(text, contains('본문 문장'));
      expect(text, isNot(contains('스포일러 주의')));
      expect(text, isNot(contains('미리보기 카드')));
      expect(text, isNot(contains('동영상 안내')));
    });
  });

  group('Arca parser', () {
    test('list rows have number and title', () {
      final page = Sources.parseArcaList(fixture('arca_list.html'), 'breaking');
      expect(page.rows.length, greaterThan(5));
      for (final r in page.rows) {
        expect(int.tryParse(r.articleNo), isNotNull, reason: 'articleNo ${r.articleNo}');
        expect(r.title, isNotEmpty);
      }
    });

    test('article has title and body', () {
      final a = Sources.parseArcaArticle(fixture('arca_article.html'));
      expect(a.title, isNotEmpty);
      expect(a.blocks, isNotEmpty);
    });
  });

  group('links', () {
    test('DC article link', () {
      final t = Sources.parseLink('https://gall.dcinside.com/mgallery/board/view/?id=abc&no=12');
      expect(t?.site, Site.dc);
      expect(t?.id, 'abc');
      expect(t?.articleNo, '12');
    });

    test('Arca article link', () {
      final t = Sources.parseLink('https://arca.live/b/breaking/345?p=2');
      expect(t?.site, Site.arca);
      expect(t?.id, 'breaking');
      expect(t?.articleNo, '345');
    });

    test('non-article and foreign links are null, never a broken route', () {
      expect(Sources.parseLink('https://gall.dcinside.com/'), isNull);
      expect(Sources.parseLink('https://gall.dcinside.com/abc'), isNull);
      expect(Sources.parseLink('https://example.com/b/x/1'), isNull);
      expect(Sources.parseLink('javascript:alert(1)'), isNull);
    });
  });

  group('paginator', () {
    const style = TextStyle(fontSize: 16, fontFamily: 'Roboto');
    Paginator make(int lines) => Paginator(width: 300, lineHeight: 24, linesPerPage: lines, textStyle: style);

    test('no page exceeds its line slots and no text is lost', () async {
      final source = [
        for (var i = 0; i < 80; i++) ParaBlock([Run('문단 $i 가나다라마바사 ' * (i % 7 + 1))]),
        const ImageBlock('https://x/y.png'),
        ParaBlock([const Run('끝')]),
      ];
      final pages = await make(12).paginate(source);
      var slots = 0;
      final buf = StringBuffer();
      for (final p in pages) {
        slots = 0;
        for (final item in p) {
          switch (item) {
            case LineItem l:
              slots += 1;
              buf.writeAll(l.runs.map((r) => r.text));
            case ImageItem i:
              slots += i.lines;
          }
        }
        expect(slots, lessThanOrEqualTo(12));
      }
      final expected = source.whereType<ParaBlock>().map((b) => b.runs.map((r) => r.text).join()).join();
      expect(buf.toString().replaceAll(RegExp(r'\s'), ''), expected.replaceAll(RegExp(r'\s'), ''));
    });

    test('every line fits the width in the drawn style, links included', () async {
      // Letter spacing and a wider link face must be measured, or the reader
      // clips the last character of a line.
      const spaced = TextStyle(fontSize: 16, fontFamily: 'Roboto', letterSpacing: 0.8);
      const link = TextStyle(fontWeight: FontWeight.w700, letterSpacing: 2);
      final p = Paginator(width: 300, lineHeight: 24, linesPerPage: 50, textStyle: spaced, linkStyle: link);
      final pages = await p.paginate([
        for (var i = 0; i < 20; i++)
          // Latin text: the test font has no Hangul glyphs to measure.
          // Many short words, so lines fill to the edge.
          ParaBlock([Run('ab ' * (i + 3)), Run('cd ' * 40, 'https://gall.dcinside.com/x'), const Run(' end')]),
      ]);
      for (final line in pages.expand((pg) => pg).whereType<LineItem>()) {
        // A trailing space may hang past the edge, as in any line break; it is
        // invisible, so it is left out of the measurement.
        final runs = [...line.runs];
        while (runs.isNotEmpty && runs.last.text.trimRight() != runs.last.text) {
          final t = runs.last.text.trimRight();
          if (t.isEmpty) {
            runs.removeLast();
          } else {
            runs.last = Run(t, runs.last.href);
          }
        }
        final painter = TextPainter(
          text: TextSpan(style: spaced, children: [
            for (final r in runs) TextSpan(text: r.text, style: r.href == null ? null : link),
          ]),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        expect(painter.width, lessThanOrEqualTo(300.5), reason: line.runs.map((r) => r.text).join());
        painter.dispose();
      }
    });

    test('title fills the top of page 1 only, then a blank line', () async {
      final p = Paginator(width: 300, lineHeight: 24, linesPerPage: 5, textStyle: style, title: '제목');
      final pages = await p.paginate([for (var i = 0; i < 12; i++) ParaBlock([Run('줄 $i')])]);
      final first = pages.first.cast<LineItem>();
      expect(first.first.heading, isTrue);
      expect(first.first.runs.single.text, '제목');
      expect(first[1].runs, isEmpty, reason: 'blank line after the title');
      for (final page in pages.skip(1)) {
        expect(page.whereType<LineItem>().any((l) => l.heading), isFalse);
      }
    });

    test('empty input yields one empty page', () async {
      expect((await make(10).paginate(const [])).length, 1);
    });

    test('image never straddles a page boundary', () async {
      final blocks = [
        for (var i = 0; i < 5; i++) ParaBlock([Run('line $i')]),
        const ImageBlock('https://x/y.png'),
      ];
      final pages = await make(10).paginate(blocks);
      for (final p in pages) {
        final img = p.whereType<ImageItem>().length;
        if (img > 0) expect(p.whereType<ImageItem>().first.lines, lessThanOrEqualTo(10));
      }
    });
  });

  group('updater version compare', () {
    test('numeric, not decimal', () {
      expect(Updater.isNewer('v1.07', 'v1.0602'), isTrue);
      expect(Updater.isNewer('v1.0603', 'v1.0602'), isTrue);
      expect(Updater.isNewer('v1.0602', 'v1.0602'), isFalse);
      expect(Updater.isNewer('v1.0601', 'v1.0602'), isFalse);
      expect(Updater.isNewer('v.1.0601', 'v1.06'), isTrue);
      expect(Updater.isNewer('v2.00', 'v1.99'), isTrue);
    });
  });

  group('challenge detection', () {
    test('plain page is not a challenge', () {
      expect(looksLikeChallenge(200, fixture('dc_list.html')), isFalse);
      expect(looksLikeChallenge(200, fixture('arca_list.html')), isFalse);
    });

    test('cloudflare interstitial is', () {
      expect(looksLikeChallenge(403, '<title>Just a moment...</title><div id="challenge-running">'), isTrue);
    });

    test('any refusal or challenge counts, on any site and status', () {
      expect(looksLikeChallenge(403, '<h1>Access denied</h1>'), isTrue);
      expect(looksLikeChallenge(429, ''), isTrue);
      expect(looksLikeChallenge(200, fixture('arca_challenge.html')), isTrue);
      expect(looksLikeChallenge(503, '<h1>Service Unavailable</h1>'), isFalse, reason: 'retried as a server error');
    });

    test('real Arca challenge page is detected, real pages are not', () {
      // arca_challenge.html: what Arca returned to Dart's HTTP client (403).
      expect(looksLikeChallenge(403, fixture('arca_challenge.html')), isTrue);
      expect(isChallengePage(fixture('arca_challenge.html')), isTrue);
      // The WebView accepts a page only when it is not a challenge, whatever
      // the status; normal pages must never look like one.
      for (final f in ['arca_list.html', 'arca_article.html', 'dc_list.html', 'dc_article.html']) {
        expect(isChallengePage(fixture(f)), isFalse, reason: f);
      }
    });

    test('a Turnstile widget inside a normal page is not a challenge', () {
      final page = fixture('arca_article.html').replaceFirst(
          '</body>',
          '<div class="cf-turnstile"><input type="hidden" name="cf-turnstile-response" '
              'id="cf-chl-widget-ab12c_response"></div></body>');
      expect(page, contains('cf-chl-widget'));
      expect(isChallengePage(page), isFalse);
    });
  });

  group('storage and backup', () {
    final tmp = Directory.systemTemp.createTempSync('articlereader_test');
    setUpAll(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tmp.path,
      );
    });
    tearDownAll(() => tmp.deleteSync(recursive: true));

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await Store.init();
    });

    test('page restore keeps DC and Arca apart', () async {
      final s = Store.instance;
      await s.savePage(Site.dc, 'same', '1', 4);
      await s.savePage(Site.arca, 'same', '1', 9);
      expect(s.pageOf(Site.dc, 'same', '1'), 4);
      expect(s.pageOf(Site.arca, 'same', '1'), 9);
      await s.savePage(Site.dc, 'same', '1', 5);
      expect(s.pageOf(Site.dc, 'same', '1'), 5);
      expect(s.pageOf(Site.arca, 'same', '1'), 9);
    });

    test('page restore is capped at 100', () async {
      final s = Store.instance;
      for (var i = 0; i < 130; i++) {
        await s.savePage(Site.dc, 'b', '$i', 1);
      }
      expect(s.pageOf(Site.dc, 'b', '0'), 0);
      expect(s.pageOf(Site.dc, 'b', '129'), 1);
    });

    test('custom names override the title, clear on empty, go with the item', () async {
      final s = Store.instance;
      const item = Item(site: Site.dc, id: 'cn', title: '원래 제목');
      await s.addRecent(item);
      expect(s.displayName(item), '원래 제목');
      await s.setCustomName(item.key, '  내 이름 ');
      expect(s.displayName(item), '내 이름');
      await s.addRecent(item.copyWith(offset: 3)); // a later visit keeps it
      expect(s.displayName(item), '내 이름');
      expect(s.exportRaw().keys, contains(Store.kCustomNames), reason: 'backed up');
      await s.setCustomName(item.key, '');
      expect(s.displayName(item), '원래 제목');
      await s.setCustomName(item.key, '다시');
      await s.removeRecent({item.key});
      expect(s.customNames, isEmpty);
    });

    test('numeric settings default, clamp to the range and snap to steps', () async {
      final s = Store.instance;
      expect(s.number(NumSetting.textScale), 1.0);
      expect(s.number(NumSetting.lineSpacing), 1.6);
      await s.setNumber(NumSetting.textScale, 1.23);
      expect(s.number(NumSetting.textScale), 1.25);
      await s.setNumber(NumSetting.textScale, 0.1);
      expect(s.number(NumSetting.textScale), 0.5);
      await s.setNumber(NumSetting.uiScale, 9);
      expect(s.number(NumSetting.uiScale), 1.5);
      await s.setNumber(NumSetting.margin, 1.26);
      expect(s.number(NumSetting.margin), 1.25);
      expect(s.number(NumSetting.letterSpacing), 0);
      await s.setNumber(NumSetting.letterSpacing, -0.03);
      expect(s.number(NumSetting.letterSpacing), -0.03);
      expect(NumSetting.lineSpacing.snap(9), 3.0);
      // Steps from the minimum compare equal however they are reached.
      expect(NumSetting.lineSpacing.snap(1.2 + 0.1 + 0.1 + 0.1), 1.5);
      await s.setNumber(NumSetting.lineSpacing, 1.8);
      await s.setSansReading(true);
      expect(s.sansReading, isTrue);
      expect(s.exportRaw().keys,
          containsAll([Store.kTextScale, Store.kUiScale, Store.kLineSpacing, Store.kMargin, Store.kReadingFont]),
          reason: 'backed up');
    });

    test('vertical margin follows the old single margin until either is changed', () async {
      SharedPreferences.setMockInitialValues({Store.kMargin: '1.75'});
      await Store.init();
      final s = Store.instance;
      expect(s.number(NumSetting.marginV), 1.75);
      await s.setNumber(NumSetting.margin, 0.5);
      expect(s.number(NumSetting.marginV), 1.75);
      await s.setBoldReading(true);
      await s.resetReading();
      expect(s.number(NumSetting.margin), 1.0);
      expect(s.number(NumSetting.marginV), 1.0);
      expect(s.boldReading, isFalse);
    });

    test('update download is kept, reused, and never left half done', () async {
      final adapter = _Bytes([1, 2, 3, 4]);
      Updater.downloadAdapter = adapter;
      addTearDown(() => Updater.downloadAdapter = null);
      UpdateInfo info(String tag, int size) => UpdateInfo('1.0', tag, true, 'https://example.com/a.apk', apkSize: size);
      final progress = <double>[];
      final apk = await Updater.download(info('v2.0', 4), onProgress: progress.add);
      expect(await apk.readAsBytes(), [1, 2, 3, 4]);
      expect(progress.last, 1.0);
      await Updater.download(info('v2.0', 4));
      expect(adapter.requests, 1, reason: 'already there');

      await expectLater(Updater.download(info('v2.1', 9)), throwsA(isA<ScrapeException>()));
      expect(apk.existsSync(), isFalse, reason: 'the older version is dropped');
      expect(File(apk.path.replaceFirst('v2.0', 'v2.1')).existsSync(), isFalse, reason: 'truncated');
      await Updater.clearDownloads();
      expect(apk.parent.existsSync(), isFalse);
    });

    test('visited key matches legacy URL format', () async {
      await Store.instance.markVisited(Site.arca, 'c', '7');
      expect(Store.instance.visited, contains('/arcalive?channelId=c&articleNo=7'));
    });

    test('external links are remembered by their URL, alongside articles', () async {
      await Store.instance.markVisitedKey('https://example.com/page');
      await Store.instance.markVisited(Site.dc, 'b', '1');
      expect(Store.instance.visited, containsAll(['https://example.com/page', '/dc?boardId=b&articleNo=1']));
    });

    test('backup round trip and rejects foreign files', () async {
      final s = Store.instance;
      await s.addBookmark('x_1');
      final json = await Backup.create();
      expect(jsonDecode(json)['app'], 'ArticleReader');
      await s.toggleBookmark('x_1');
      await Backup.restore(json);
      expect(s.bookmarks, contains('x_1'));
      expect(() => Backup.restore('{"app":"Other","data":{}}'), throwsFormatException);
      expect(() => Backup.restore('not json'), throwsFormatException);
    });
  });
}

/// Answers every request with [bytes].
class _Bytes implements HttpClientAdapter {
  _Bytes(this.bytes);
  final List<int> bytes;
  var requests = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    requests++;
    return ResponseBody.fromBytes(bytes, 200, headers: {
      Headers.contentLengthHeader: ['${bytes.length}'],
    });
  }

  @override
  void close({bool force = false}) {}
}
