import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/store.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.init();
  darkMode.value = Store.instance.dark;
  uiScale.value = Store.instance.uiScale;
  textScale.value = Store.instance.textScale;
  // Android only; the Chrome preview has no system bars.
  if (!kIsWeb) await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const ArticleReaderApp());
}

class ArticleReaderApp extends StatelessWidget {
  const ArticleReaderApp({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([darkMode, uiScale]),
        builder: (context, _) => MaterialApp(
          title: 'ArticleReader',
          debugShowCheckedModeBanner: false,
          // Theme changes swap at once: no cross-fade on e-ink.
          themeAnimationDuration: Duration.zero,
          theme: Eink.theme(dark: darkMode.value),
          builder: (context, child) => UiScale(scale: uiScale.value, child: child!),
          navigatorObservers: [NavHistory.instance],
          home: const HomeScreen(),
        ),
      );
}
