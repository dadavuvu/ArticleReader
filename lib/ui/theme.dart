import 'package:flutter/material.dart';

import '../core/net.dart' show kWeb;
import '../core/store.dart';

/// Current theme; `MaterialApp` listens to it. Set by [loadSettings].
final darkMode = ValueNotifier<bool>(false);

/// Whole-interface zoom ([UiScale]) and the reader page style. Set by
/// [loadSettings], changed in 설정.
final uiScale = ValueNotifier<double>(1.0);
final textScale = ValueNotifier<double>(1.0);
final lineSpacing = ValueNotifier<double>(1.6);
final readerMargin = ValueNotifier<double>(1.0);
final readerMarginV = ValueNotifier<double>(1.0);
final readerLetterSpacing = ValueNotifier<double>(0);
final sansReading = ValueNotifier<bool>(false);
final boldReading = ValueNotifier<bool>(false);

/// Copies the stored settings into the notifiers above: at launch, and after
/// a backup restore or a reset.
void loadSettings() {
  final store = Store.instance;
  darkMode.value = store.dark;
  uiScale.value = store.number(NumSetting.uiScale);
  textScale.value = store.number(NumSetting.textScale);
  lineSpacing.value = store.number(NumSetting.lineSpacing);
  readerMargin.value = store.number(NumSetting.margin);
  readerMarginV.value = store.number(NumSetting.marginV);
  readerLetterSpacing.value = store.number(NumSetting.letterSpacing);
  sansReading.value = store.sansReading;
  boldReading.value = store.boldReading;
}

/// Zooms everything below it, dialogs included: lays the app out in a
/// smaller (or larger) logical screen and stretches it to the real one. Text,
/// icons, borders and touch targets all grow together, unlike text scaling.
class UiScale extends StatelessWidget {
  const UiScale({super.key, required this.scale, required this.child});
  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (scale == 1.0) return child;
    final mq = MediaQuery.of(context);
    return MediaQuery(
      data: mq.copyWith(
        size: mq.size / scale,
        devicePixelRatio: mq.devicePixelRatio * scale,
        padding: mq.padding / scale,
        viewPadding: mq.viewPadding / scale,
        viewInsets: mq.viewInsets / scale,
      ),
      child: FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(size: mq.size / scale, child: child),
      ),
    );
  }
}

/// Material 3 structure (type scale, shapes, 48 dp targets, top bar and
/// navigation bar layout) drawn the e-ink way: black and white plus one grey,
/// outlines instead of shadows or tonal surfaces, and no animation anywhere
/// (no ripples, state-layer fades or page transitions).
///
/// Material's own buttons are not used: their state layers fade in and out,
/// which ghosts on e-ink. The widgets below are plain gesture detectors.
class Eink {
  Eink._();

  /// Material 3 shape scale.
  static const radiusSmall = 8.0;
  static const radiusMedium = 12.0;
  static const radiusLarge = 16.0;
  static const radiusDialog = 28.0;

  /// Minimum touch target.
  static const target = 48.0;

  /// Fonts bundled in assets/fonts (see pubspec.yaml), as in the legacy app:
  /// Dotum for the interface and links, Batang for article text.
  static const uiFont = 'KoPubWorld Dotum';
  static const readingFont = 'KoPubWorld Batang';

  static ThemeData theme({required bool dark}) {
    final bg = dark ? Colors.black : Colors.white;
    final fg = dark ? Colors.white : Colors.black;
    // The only grey. Dark enough to read on a 16-level e-ink panel.
    final muted = dark ? const Color(0xFFBDBDBD) : const Color(0xFF424242);
    final hairline = dark ? const Color(0xFF757575) : const Color(0xFF9E9E9E);
    final tone = dark ? const Color(0xFF262626) : const Color(0xFFEEEEEE);
    final scheme = ColorScheme(
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: fg,
      onPrimary: bg,
      primaryContainer: tone,
      onPrimaryContainer: fg,
      secondary: fg,
      onSecondary: bg,
      secondaryContainer: tone,
      onSecondaryContainer: fg,
      error: fg,
      onError: bg,
      surface: bg,
      onSurface: fg,
      onSurfaceVariant: muted,
      surfaceContainerLowest: bg,
      surfaceContainerLow: bg,
      surfaceContainer: bg,
      surfaceContainerHigh: tone,
      surfaceContainerHighest: tone,
      outline: fg,
      outlineVariant: hairline,
      shadow: Colors.transparent,
      scrim: Colors.black,
      surfaceTint: Colors.transparent,
    );
    final base = Typography.material2021(platform: TargetPlatform.android);
    // KoPubWorld Dotum everywhere, as in the legacy app; the reader uses Batang.
    final text = (dark ? base.white : base.black).apply(bodyColor: fg, displayColor: fg, fontFamily: Eink.uiFont);
    OutlineInputBorder field(Color c, double w) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: BorderSide(color: c, width: w),
        );
    return ThemeData(
      useMaterial3: true,
      fontFamily: Eink.uiFont,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      textTheme: text,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      focusColor: Colors.transparent,
      dividerColor: hairline,
      iconTheme: IconThemeData(color: fg, size: 24),
      textSelectionTheme: TextSelectionThemeData(cursorColor: fg, selectionColor: tone, selectionHandleColor: fg),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: false,
        hintStyle: text.bodyLarge?.copyWith(color: muted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        // One border for every state: InputDecorator animates between border
        // states for ~170 ms, so identical borders leave nothing to animate.
        border: field(fg, 1.5),
        enabledBorder: field(fg, 1.5),
        focusedBorder: field(fg, 1.5),
        disabledBorder: field(muted, 1),
        // The hint vanishes in one frame when typing starts.
        hintFadeDuration: Duration.zero,
      ),
      // Every platform, so the Chrome preview (Windows/macOS target) matches Android.
      pageTransitionsTheme: PageTransitionsTheme(builders: {
        for (final p in TargetPlatform.values) p: const _NoTransitions(),
      }),
    );
  }

  /// Key for a screen's root widget. Flutter's Material widgets cross-fade
  /// colour changes over ~200 ms, which ghosts on e-ink. A new key on theme
  /// change rebuilds the subtree, so the new colours appear in one frame.
  static Key themeKey(BuildContext context) => ValueKey(Theme.of(context).brightness);

  /// Thin divider line in the outline colour.
  static BorderSide hairline(BuildContext context) =>
      BorderSide(color: Theme.of(context).colorScheme.outlineVariant, width: 1);
}

class _NoTransitions extends PageTransitionsBuilder {
  const _NoTransitions();
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation, Widget child) =>
      child;
}

/// Scrolling for the rare page that may not fit (settings at a large zoom):
/// the content follows the finger and stops when it lifts. No fling, no
/// overscroll stretch or glow, so nothing moves on its own.
class StillScroll extends StatelessWidget {
  const StillScroll({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(overscroll: false, scrollbars: false),
        child: SingleChildScrollView(physics: const _NoFling(), child: child),
      );
}

class _NoFling extends ClampingScrollPhysics {
  const _NoFling({super.parent});

  @override
  _NoFling applyTo(ScrollPhysics? ancestor) => _NoFling(parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) => null;
}

/// Route that swaps screens instantly. The page is kept in the route
/// settings so [NavHistory] can open it again with "앞으로".
Future<T?> pushPlain<T>(BuildContext context, Widget page) => Navigator.of(context).push<T>(
      PageRouteBuilder<T>(
        settings: RouteSettings(arguments: page),
        pageBuilder: (_, _, _) => page,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      ),
    );

/// Browser-style back/forward. Every screen pop (bar button or system back)
/// remembers the page; "앞으로" reopens it. Opening a new screen or going home
/// clears the forward list, as in a browser.
class NavHistory extends NavigatorObserver with ChangeNotifier {
  NavHistory._();
  static final instance = NavHistory._();

  final _forward = <Widget>[];
  bool _replaying = false;

  bool get canForward => _forward.isNotEmpty;

  void forward(BuildContext context) {
    if (_forward.isEmpty) return;
    _replaying = true;
    try {
      pushPlain<void>(context, _forward.removeLast());
    } finally {
      _replaying = false;
    }
    notifyListeners();
  }

  void home(BuildContext context) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    _forward.clear();
    notifyListeners();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // Dialogs are PopupRoutes and do not count.
    if (route is PageRoute && !_replaying && _forward.isNotEmpty) {
      _forward.clear();
      notifyListeners();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final page = route.settings.arguments;
    if (route is PageRoute && page is Widget) {
      _forward.add(page);
      notifyListeners();
    }
  }
}

/// Material 3 style dialog (28 dp corners) that appears instantly, flat with
/// an outline. Start the content with [DialogTitle].
Future<T?> showPlain<T>(BuildContext context, WidgetBuilder builder) => showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '닫기',
      barrierColor: Colors.black54,
      transitionDuration: Duration.zero,
      pageBuilder: (ctx, _, _) => SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 280, maxWidth: 420),
              // Not Material(): its colour animation would run on e-ink.
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surface,
                  border: Border.all(color: Theme.of(ctx).colorScheme.outline, width: 1.5),
                  borderRadius: BorderRadius.circular(Eink.radiusDialog),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Padding(padding: const EdgeInsets.fromLTRB(24, 24, 24, 20), child: Builder(builder: builder)),
                ),
              ),
            ),
          ),
        ),
      ),
    );

/// Headline at the top of a [showPlain] dialog.
class DialogTitle extends StatelessWidget {
  const DialogTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Text(text, style: Theme.of(context).textTheme.headlineSmall),
      );
}

/// Right-aligned row of dialog buttons, spaced 8 dp apart.
class DialogActions extends StatelessWidget {
  const DialogActions(this.children, {super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: children),
      );
}

/// Stadium button with the Material 3 filled and outlined looks. Disabled
/// buttons drop to a grey hairline and regular weight: weight survives e-ink
/// where a faint colour change does not.
class PlainButton extends StatelessWidget {
  const PlainButton(this.label, this.onPressed, {super.key, this.filled = false, this.icon, this.compact = false});
  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final IconData? icon;

  /// 36 dp tall instead of 48, for secondary action rows.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    final fill = filled && enabled;
    final fg = fill ? cs.onPrimary : (enabled ? cs.onSurface : cs.onSurfaceVariant);
    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        onTap: onPressed,
        behavior: HitTestBehavior.opaque,
        child: Container(
          constraints: BoxConstraints(minHeight: compact ? 36 : Eink.target, minWidth: compact ? 48 : 64),
          padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 20),
          decoration: ShapeDecoration(
            color: fill ? cs.primary : cs.surface,
            shape: StadiumBorder(
              side: BorderSide(color: enabled ? cs.outline : cs.outlineVariant, width: enabled && !fill ? 1.5 : 1),
            ),
          ),
          // Hugs its label (no Container.alignment, which would fill the width);
          // the min constraints still apply, so it stays centred in them.
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 8)],
            Text(
              label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: fg,
                    fontWeight: enabled ? FontWeight.w700 : FontWeight.w400,
                  ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// 48 dp round icon button. [selected] fills the circle, like a Material 3
/// filled icon toggle.
class PlainIconButton extends StatelessWidget {
  const PlainIconButton(this.icon, this.label, this.onPressed,
      {super.key, this.selected = false, this.background = false, this.compact = false});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool selected;

  /// Draws a surface-coloured disc behind the icon, for buttons over images.
  final bool background;

  /// 40 dp target with a 32 dp disc, for overlays on small cards.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onPressed,
        behavior: HitTestBehavior.opaque,
        child: SizedBox.square(
          dimension: compact ? 40 : Eink.target,
          child: Center(
            child: Container(
              width: compact ? 32 : 40,
              height: compact ? 32 : 40,
              decoration: selected || background
                  ? BoxDecoration(
                      color: selected ? cs.primary : cs.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: cs.outline),
                    )
                  : null,
              child: Icon(icon, size: compact ? 20 : 24, color: selected ? cs.onPrimary : cs.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}

/// Material 3 segmented button: one stadium split into options, the chosen
/// one filled.
class Segmented<T> extends StatelessWidget {
  const Segmented({super.key, required this.options, required this.value, required this.onChanged});
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final entries = options.entries.toList();
    return Container(
      height: 40,
      // Clip to the stadium, then draw its outline on top: drawn underneath,
      // the segment fills covered it at the rounded ends.
      decoration: const ShapeDecoration(shape: StadiumBorder()),
      foregroundDecoration: ShapeDecoration(shape: StadiumBorder(side: BorderSide(color: cs.outline, width: 1.5))),
      clipBehavior: Clip.antiAlias,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < entries.length; i++)
          Semantics(
            button: true,
            selected: entries[i].key == value,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(entries[i].key),
              child: Container(
                constraints: const BoxConstraints(minWidth: 52),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: entries[i].key == value ? cs.primary : cs.surface,
                  border: i > 0 ? Border(left: BorderSide(color: cs.outline, width: 1.5)) : null,
                ),
                child: Text(
                  entries[i].value,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: entries[i].key == value ? cs.onPrimary : cs.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Material 3 small top app bar: 64 dp, title on the left, actions on the
/// right, and a hairline under it so the edge shows on e-ink.
class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.title, this.actions = const []});
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
        height: 64,
        padding: const EdgeInsets.only(left: 16, right: 4),
        decoration: BoxDecoration(border: Border(bottom: Eink.hairline(context))),
        child: LayoutBuilder(
          builder: (context, c) => Row(children: [
            Expanded(
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleLarge),
            ),
            // Shrinks only when the buttons alone are wider than the bar (a
            // phone at a large 화면 배율).
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: c.maxWidth),
              child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: actions)),
            ),
          ]),
        ),
      );
}

/// Previous / label / next row under paged content.
class Pager extends StatelessWidget {
  const Pager({super.key, required this.label, this.onPrev, this.onNext});
  final String label;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  static const height = 52.0;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(border: Border(top: Eink.hairline(context))),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          // As in the legacy pagers, an unavailable direction is hidden (space
          // kept) rather than shown as a dead grey button.
          _slot(PlainButton('이전', onPrev, icon: Icons.chevron_left, compact: true), onPrev != null),
          SizedBox(
            width: 96,
            child: Text(label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          ),
          _slot(PlainButton('다음', onNext, icon: Icons.chevron_right, compact: true), onNext != null),
        ]),
      );

  static Widget _slot(Widget button, bool shown) =>
      Visibility(visible: shown, maintainSize: true, maintainAnimation: true, maintainState: true, child: button);
}

/// Material 3 outlined card. [selected] thickens the outline.
class PlainCard extends StatelessWidget {
  const PlainCard({super.key, required this.child, this.selected = false});
  final Widget child;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(Eink.radiusMedium);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(color: cs.surface, shape: RoundedRectangleBorder(borderRadius: radius)),
      // Outline on top: drawn underneath, the cover image covered it at the
      // rounded corners and along the top edge.
      foregroundDecoration: ShapeDecoration(
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: selected ? BorderSide(color: cs.outline, width: 3) : BorderSide(color: cs.outline),
        ),
      ),
      child: child,
    );
  }
}

/// Shows an error code with an icon and an optional retry button.
class ErrorBox extends StatelessWidget {
  const ErrorBox(this.code, {super.key, this.onRetry});
  final String code;
  final VoidCallback? onRetry;

  static String describe(Object error) => switch (error.toString()) {
        'TIMEOUT' => '응답 시간이 초과되었습니다.',
        'NETWORK' => '네트워크에 연결할 수 없습니다.',
                'CHALLENGE_FAILED' => '사이트의 봇 확인을 통과하지 못했습니다.',
        'DOWNLOAD_FAILED' => '새 버전을 받지 못했습니다. 다시 시도해 주세요.',
        'INSTALL_FAILED' => '설치하지 못했습니다.',
        'WEB_PROXY_DOWN' => 'Chrome 미리보기용 프록시가 꺼져 있습니다. dart run tool/cors_proxy.dart 를 실행하세요.',
        'GALLERY_NOT_FOUND' || 'UNKNOWN_GALLERY' => '갤러리/채널을 찾을 수 없습니다.',
        'ARTICLE_NOT_FOUND' => '글을 찾을 수 없습니다.',
        'CONTENT_NOT_FOUND' => '본문을 읽을 수 없습니다.',
        final c => '오류: $c',
      };

  /// After a failed bot check, a retry shows the check on screen (Fetcher),
  /// so the button says so.
  static Widget retryButton(String code, VoidCallback onRetry) => code == 'CHALLENGE_FAILED' && !kWeb
      ? PlainButton('봇 확인 열기', onRetry, filled: true, icon: Icons.verified_user)
      : PlainButton('다시 시도', onRetry, filled: true, icon: Icons.refresh);

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error, size: 48),
              const SizedBox(height: 16),
              Text(describe(code), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
              if (onRetry != null) ...[
                const SizedBox(height: 24),
                retryButton(code, onRetry!),
              ],
            ],
          ),
        ),
      );
}

/// Centred one-line message for empty and loading states.
class Message extends StatelessWidget {
  const Message(this.text, {super.key, this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
          ],
          Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
        ]),
      );
}
