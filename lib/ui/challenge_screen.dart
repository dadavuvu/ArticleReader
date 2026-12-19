import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../core/fetcher.dart';
import 'theme.dart';

/// Navigator of the app, so [Fetcher] can show the check without a context.
final appNavigator = GlobalKey<NavigatorState>();

/// Connects [Fetcher.onManualChallenge] to [ChallengeScreen].
void installManualChallenge() {
  Fetcher.instance.onManualChallenge = (uri) async {
    final context = appNavigator.currentContext;
    if (context == null) return null;
    // A full-screen popup route rather than a page: NavHistory ignores it, so
    // "앞으로" never reopens a finished check.
    return showGeneralDialog<(String, Uri)>(
      context: context,
      barrierDismissible: false,
      transitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => ChallengeScreen(uri: uri),
    );
  };
}

/// The site's bot check in a visible WebView, for checks the hidden one cannot
/// pass (an interactive Turnstile). Closes itself with the page once it is
/// past the check; 닫기 gives up (null).
class ChallengeScreen extends StatefulWidget {
  const ChallengeScreen({super.key, required this.uri});
  final Uri uri;

  @override
  State<ChallengeScreen> createState() => _ChallengeScreenState();
}

class _ChallengeScreenState extends State<ChallengeScreen> {
  Timer? _poll;
  var _done = false;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _watch(InAppWebViewController c) {
    _poll = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      if (_done) return;
      try {
        final page = await Fetcher.passedPage(c);
        if (page == null || _done || !mounted) return;
        _done = true;
        Navigator.of(context).pop(page);
      } catch (_) {
        // Page mid-navigation; try again.
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      key: Eink.themeKey(context),
      body: SafeArea(
        child: Column(children: [
          TopBar(title: '봇 확인', actions: [
            PlainIconButton(Icons.close, '닫기', () => Navigator.of(context).pop()),
          ]),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(border: Border(bottom: Eink.hairline(context))),
            child: Text(
              '${widget.uri.host}의 봇 확인을 직접 통과해 주세요. 통과하면 자동으로 닫힙니다.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri.uri(widget.uri)),
              initialSettings: InAppWebViewSettings(userAgent: Fetcher.webViewUserAgent(widget.uri)),
              onWebViewCreated: _watch,
            ),
          ),
        ]),
      ),
    );
  }
}
