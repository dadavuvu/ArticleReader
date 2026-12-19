import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/store.dart';
import 'ui/challenge_screen.dart';
import 'ui/home_screen.dart';
import 'ui/settings_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.init();
  darkMode.value = Store.instance.dark;
  final store = Store.instance;
  uiScale.value = store.number(NumSetting.uiScale);
  textScale.value = store.number(NumSetting.textScale);
  lineSpacing.value = store.number(NumSetting.lineSpacing);
  readerMargin.value = store.number(NumSetting.margin);
  sansReading.value = store.sansReading;
  // Android only; the Chrome preview has no system bars.
  if (!kIsWeb) await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const ArticleReaderApp());
  // Android only: the APK cannot be installed from the Chrome preview.
  if (!kIsWeb) {
    WidgetsBinding.instance.addPostFrameCallback((_) => checkUpdateOnLaunch(() => appNavigator.currentContext));
  }
}

class ArticleReaderApp extends StatelessWidget {
  const ArticleReaderApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Here rather than in main, so a hot reload of a running app gets it too;
    // without it a failed bot check would only show an error.
    installManualChallenge();
    return ListenableBuilder(
      listenable: Listenable.merge([darkMode, uiScale]),
      builder: (context, _) => MaterialApp(
        title: 'ArticleReader',
        debugShowCheckedModeBanner: false,
        // Theme changes swap at once: no cross-fade on e-ink.
        themeAnimationDuration: Duration.zero,
        theme: Eink.theme(dark: darkMode.value),
        builder: (context, child) => UiScale(scale: uiScale.value, child: child!),
        navigatorKey: appNavigator,
        navigatorObservers: [NavHistory.instance],
        home: const HomeScreen(),
      ),
    );
  }
}
