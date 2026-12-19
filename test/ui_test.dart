import 'dart:io';

import 'package:articlereader/core/models.dart';
import 'package:articlereader/core/store.dart';
import 'package:articlereader/main.dart';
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
    darkMode.value = Store.instance.dark;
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
}
