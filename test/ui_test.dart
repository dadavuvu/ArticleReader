import 'dart:io';

import 'package:articlereader/core/models.dart';
import 'package:articlereader/core/store.dart';
import 'package:articlereader/core/updater.dart';
import 'package:articlereader/main.dart';
import 'package:articlereader/ui/appearance_screen.dart';
import 'package:articlereader/ui/reader_screen.dart';
import 'package:articlereader/ui/settings_screen.dart';
import 'package:articlereader/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tmp = Directory.systemTemp.createTempSync('articlereader_ui');

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp.path,
    );
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  Future<void> boot(WidgetTester tester, {Map<String, Object> prefs = const {}}) async {
    SharedPreferences.setMockInitialValues(prefs);
    await tester.runAsync(Store.init);
    loadSettings();
    await tester.pumpWidget(const ArticleReaderApp());
    await tester.pump();
  }

  testWidgets('home screen builds with an empty library', (tester) async {
    await boot(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(Scaffold), findsWidgets);
  });

  testWidgets('home screen shows a saved text item', (tester) async {
    await boot(tester);
    await tester.runAsync(() async {
      await Store.instance.writeText('t1', '본문');
      await Store.instance.addRecent(const Item(
        site: Site.text, id: 't1', articleNo: null, title: '내 텍스트 파일', author: '', thumbnail: '', offset: 0,
      ));
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const ArticleReaderApp());
    await tester.pump();
    expect(find.text('내 텍스트 파일'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('theme toggle swaps instantly, with no pending animation frames', (tester) async {
    await boot(tester);
    darkMode.value = true;
    await tester.pump();
    final bg = Theme.of(tester.element(find.byType(Scaffold).first)).scaffoldBackgroundColor;
    expect(bg, Colors.black, reason: 'theme applied in the very first frame, no cross-fade');
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'no animation keeps running');
  });

  testWidgets('screen is idle: nothing keeps scheduling frames', (tester) async {
    await boot(tester);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('settings opens from home; back and forward reopen it', (tester) async {
    await boot(tester);
    await tester.tap(find.bySemanticsLabel('설정'));
    await tester.pump();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('테마'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pump();
    expect(find.byType(SettingsScreen), findsNothing);

    await tester.tap(find.bySemanticsLabel('앞으로'));
    await tester.pump();
    expect(find.byType(SettingsScreen), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('홈'));
    await tester.pump();
    expect(find.byType(SettingsScreen), findsNothing);
    expect(NavHistory.instance.canForward, isFalse, reason: 'home clears forward, like a browser');
    // One follow-up frame finishes the zero-length pop; nothing after that.
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('update dialog names the channel only on the test channel', (tester) async {
    for (final test in [false, true]) {
      await boot(tester, prefs: {Store.kChannel: test ? 'test' : 'stable'});
      await tester.tap(find.bySemanticsLabel('설정'));
      await tester.pump();
      await tester.ensureVisible(find.text('업데이트 확인'));
      await tester.tap(find.text('업데이트 확인'));
      await tester.pump();
      expect(find.text('테스트 채널'), test ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('UI scale zooms the whole app and keeps taps working', (tester) async {
    await boot(tester);
    // Global coordinates; getSize would report the unscaled local size.
    double width() => tester.getRect(find.bySemanticsLabel('설정')).width;
    final before = width();
    uiScale.value = 1.3;
    await tester.pump();
    expect(width(), closeTo(before * 1.3, 0.5));
    await tester.tap(find.bySemanticsLabel('설정'));
    await tester.pump();
    expect(find.byType(SettingsScreen), findsOneWidget, reason: 'hit testing follows the zoom');
    await tester.pump(); // settles the zero-length push
    expect(tester.binding.hasScheduledFrame, isFalse);
    uiScale.value = 1.0;
    await tester.pump();
  });

  testWidgets('reader shows the title box once, turns pages under it, and follows the page style', (tester) async {
    await boot(tester);
    await tester.runAsync(() async {
      await Store.instance.writeText('t2', List.filled(400, '가나다 라마바').join('\n'));
      await Store.instance.addRecent(const Item(
        site: Site.text, id: 't2', articleNo: null, title: '제목 상자', author: '', thumbnail: '', offset: 0,
      ));
    });
    await tester.pumpWidget(MaterialApp(theme: Eink.theme(dark: false), home: const ReaderScreen(site: Site.text, id: 't2')));
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        // File reads need real time; the paginator's yields need fake time.
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 1));
      }
    }

    await settle();
    // Title on page 1 plus the box over it.
    expect(find.text('제목 상자'), findsNWidgets(2));
    expect(tester.getBottomLeft(find.text('제목 상자').last).dy, lessThan(60), reason: 'the box is at the top');
    await tester.tapAt(const Offset(700, 300));
    await tester.pump();
    expect(find.text('제목 상자'), findsOneWidget, reason: 'the tap turns past page 1 and the box stays');
    expect(find.textContaining('2 / '), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('제목 상자'), findsNothing, reason: 'the box closes by itself');

    double lineGap() {
      final lines = tester.widgetList<Text>(find.textContaining('가나다')).toList();
      return tester.getTopLeft(find.byWidget(lines[1])).dy - tester.getTopLeft(find.byWidget(lines[0])).dy;
    }

    final before = lineGap();
    lineSpacing.value = 2.2;
    await tester.pumpWidget(MaterialApp(theme: Eink.theme(dark: false), home: const ReaderScreen(site: Site.text, id: 't2')));
    await settle();
    expect(lineGap(), greaterThan(before * 1.3));
    lineSpacing.value = 1.6;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2)); // page-number timer
  });

  testWidgets('home switches between covers and list, and remembers it', (tester) async {
    await boot(tester);
    await tester.runAsync(() async {
      for (var i = 0; i < 20; i++) {
        await Store.instance.addRecent(Item(site: Site.text, id: 'n$i', title: '글 $i'));
      }
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const ArticleReaderApp());
    await tester.pump();
    expect(find.byType(PlainCard), findsNWidgets(9));
    await tester.tap(find.text('다음'));
    await tester.pump();
    expect(find.text('글 10'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('목록으로 보기'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(PlainCard), findsNothing);
    expect(find.text('글 10'), findsOneWidget, reason: 'the page with the same item stays open');
    expect(Store.instance.homeList, isTrue);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('style preview follows the controls, on a phone at any zoom', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await boot(tester);
    await tester.tap(find.bySemanticsLabel('설정'));
    await tester.pump();
    await tester.tap(find.text('본문 스타일'));
    await tester.pump();
    expect(find.byType(AppearanceScreen), findsOneWidget);

    Text body() => tester.widget<Text>(find.textContaining('골목 끝'));
    final before = body().style!.fontSize!;
    await tester.tap(find.bySemanticsLabel('키우기').first);
    await tester.pump();
    expect(textScale.value, 1.05);
    expect(body().style!.fontSize, greaterThan(before));

    // Holding repeats until the finger lifts.
    final hold = await tester.startGesture(tester.getCenter(find.bySemanticsLabel('키우기').first));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 700));
    await hold.up();
    await tester.pump(const Duration(seconds: 1));
    expect(textScale.value, 1.2);

    await tester.ensureVisible(find.text('굵게'));
    await tester.tap(find.text('굵게'));
    await tester.pump();
    expect(body().style!.fontWeight, FontWeight.w700);
    expect(Store.instance.boldReading, isTrue);

    for (final v in [NumSetting.textScale.min, NumSetting.textScale.max]) {
      textScale.value = v;
      readerMarginV.value = 2;
      uiScale.value = 1.5;
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    uiScale.value = 1;
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('기본값으로'));
    await tester.pump();
    await tester.tap(find.text('되돌리기'));
    await tester.pump();
    await tester.pump();
    expect((textScale.value, readerMarginV.value, boldReading.value), (1.0, 1.0, false));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('launch update dialog shows the found version without checking again', (tester) async {
    await boot(tester);
    await tester.pumpWidget(MaterialApp(
      theme: Eink.theme(dark: false),
      home: const Scaffold(body: UpdateDialog(found: UpdateInfo('1.06', 'v1.08', true, 'https://example.com/a.apk'))),
    ));
    expect(find.text('최신 버전  v1.08'), findsOneWidget);
    expect(find.text('설치'), findsOneWidget);
    expect(find.text('확인 중...'), findsNothing);
  });

  testWidgets('install hands the downloaded APK to Android and reports a failure', (tester) async {
    await boot(tester);
    await tester.runAsync(() async {
      await Directory('${tmp.path}/updates').create();
      await File('${tmp.path}/updates/v1.08.apk').writeAsBytes([1, 2, 3]);
    });
    const channel = MethodChannel('articlereader/update');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      throw PlatformException(code: 'INSTALL_FAILED');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(MaterialApp(
      theme: Eink.theme(dark: false),
      home: const Scaffold(
          body: UpdateDialog(found: UpdateInfo('1.06', 'v1.08', true, 'https://example.com/a.apk', apkSize: 3))),
    ));
    await tester.tap(find.text('설치'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(calls.single.method, 'install');
    expect((calls.single.arguments as Map)['path'], endsWith('v1.08.apk'));
    expect(find.text('설치하지 못했습니다.'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
