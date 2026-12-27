import 'dart:async';

import 'package:flutter/material.dart';

import '../core/store.dart';
import 'nav_bar.dart';
import 'page_style.dart';
import 'theme.dart';

/// 본문 스타일: the reader page's type and margins, with a live preview that
/// stays on top while the controls scroll under it.
class AppearanceScreen extends StatefulWidget {
  const AppearanceScreen({super.key});

  @override
  State<AppearanceScreen> createState() => _AppearanceScreenState();
}

class _AppearanceScreenState extends State<AppearanceScreen> {
  Future<void> _reset() async {
    final ok = await showPlain<bool>(context, (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const DialogTitle('기본값으로'),
      Text('본문 스타일을 모두 기본값으로 되돌릴까요?', style: Theme.of(ctx).textTheme.bodyMedium),
      DialogActions([
        PlainButton('취소', () => Navigator.pop(ctx, false)),
        PlainButton('되돌리기', () => Navigator.pop(ctx, true), filled: true),
      ]),
    ]));
    if (ok != true) return;
    await Store.instance.resetReading();
    loadSettings();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final store = Store.instance;
    void changed() => setState(() {});
    return Scaffold(
      key: Eink.themeKey(context),
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Expanded(
            // The same area as a reader page (all but the bottom bar), so the
            // preview gets the real margins.
            child: LayoutBuilder(
              builder: (context, c) => Column(children: [
                TopBar(title: '본문 스타일', actions: [PlainIconButton(Icons.restart_alt, '기본값으로', _reset)]),
                _Preview(PageStyle.current(c.biggest, MediaQuery.sizeOf(context).height), height: c.maxHeight * 0.38),
                Expanded(
                  child: StillScroll(
                    child: Column(children: [
                      SettingRow('글자 크기', trailing: SettingStepper(textScale, NumSetting.textScale, changed)),
                      SettingRow(
                        '글꼴',
                        trailing: Segmented<bool>(
                          options: const {false: '바탕', true: '돋움'},
                          value: sansReading.value,
                          onChanged: (sans) {
                            sansReading.value = sans;
                            store.setSansReading(sans);
                            changed();
                          },
                        ),
                      ),
                      SettingRow(
                        '글자 굵기',
                        trailing: Segmented<bool>(
                          options: const {false: '보통', true: '굵게'},
                          value: boldReading.value,
                          onChanged: (bold) {
                            boldReading.value = bold;
                            store.setBoldReading(bold);
                            changed();
                          },
                        ),
                      ),
                      SettingRow('글자 간격',
                          subtitle: '글자 크기의 비율', trailing: SettingStepper(readerLetterSpacing, NumSetting.letterSpacing, changed)),
                      SettingRow('줄 간격',
                          subtitle: '글자 크기의 배수',
                          trailing: SettingStepper(lineSpacing, NumSetting.lineSpacing, changed, percent: false)),
                      SettingRow('좌우 여백', trailing: SettingStepper(readerMargin, NumSetting.margin, changed)),
                      SettingRow('위아래 여백', trailing: SettingStepper(readerMarginV, NumSetting.marginV, changed)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
          const NavBar(),
        ]),
      ),
    );
  }
}

/// The top of a reader page at real size, cut after the last whole line.
class _Preview extends StatelessWidget {
  const _Preview(this.style, {required this.height});
  final PageStyle style;
  final double height;

  static const _title = '비 오는 날의 책방';
  static const _text = '골목 끝 작은 책방에는 비 오는 날에만 켜지는 등이 하나 있다. 주인은 창가에 의자를 내놓고, '
      '젖은 우산을 받아 문 옆에 세워 둔다.\n'
      '"천천히 보세요. 비가 그치려면 아직 멀었어요."\n'
      '나는 오래된 여행기 한 권을 골라 첫 장을 펼쳤다. 1937년 봄, 어느 항구에서 시작하는 이야기였다. '
      '종이 넘기는 소리와 빗소리가 번갈아 들렸고, 시간은 글줄을 따라 느리게 흘렀다.\n';

  @override
  Widget build(BuildContext context) {
    final body = style.body(context);
    final lines = ((height - style.padding.top) / style.lineHeight).floor().clamp(1, 1000);
    // With large type the title would leave no room for the body.
    final titled = lines >= 5;
    Widget text(String s, TextStyle face, int max) => Text(s,
        style: face,
        strutStyle: style.strut,
        textScaler: TextScaler.noScaling,
        maxLines: max,
        overflow: TextOverflow.clip);
    return Semantics(
      label: '미리보기',
      excludeSemantics: true,
      child: Container(
        height: height,
        width: double.infinity,
        clipBehavior: Clip.hardEdge,
        padding: EdgeInsets.fromLTRB(style.padding.left, style.padding.top, style.padding.right, 0),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(bottom: BorderSide(color: Theme.of(context).colorScheme.outline, width: 1.5)),
        ),
        child: OverflowBox(
          alignment: Alignment.topLeft,
          maxHeight: double.infinity,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (titled) ...[text(_title, body.merge(style.title), 1), SizedBox(height: style.lineHeight)],
            // Repeated to fill the box at the smallest size.
            text(_text * 8, body, titled ? lines - 2 : lines),
          ]),
        ),
      ),
    );
  }
}

/// One line of a settings screen: title, optional subtitle, control or chevron.
class SettingRow extends StatelessWidget {
  const SettingRow(this.title, {super.key, this.subtitle, this.trailing, this.icon, this.onTap});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 72),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(border: Border(bottom: Eink.hairline(context))),
        child: Row(
          children: [
            if (icon != null) ...[Icon(icon, color: cs.onSurface), const SizedBox(width: 16)],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.bodyLarge),
                  if (subtitle != null) Text(subtitle!, style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ],
              ),
            ),
            ?trailing,
            if (onTap != null) Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// [-] 100% [+], in the setting's steps; holding a button repeats. Applied at
/// once: the setting is saved, the notifier redraws whatever listens to it,
/// and [onChanged] redraws the screen that holds the stepper.
class SettingStepper extends StatefulWidget {
  const SettingStepper(this.value, this.setting, this.onChanged, {super.key, this.percent = true});
  final ValueNotifier<double> value;
  final NumSetting setting;
  final VoidCallback onChanged;
  final bool percent;

  @override
  State<SettingStepper> createState() => _SettingStepperState();
}

class _SettingStepperState extends State<SettingStepper> {
  Timer? _hold;

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  void _change(int steps) {
    final s = widget.setting;
    final next = s.snap(widget.value.value + steps * s.step);
    if (next == widget.value.value) {
      _hold?.cancel();
      return;
    }
    widget.value.value = next;
    Store.instance.setNumber(s, next);
    widget.onChanged();
  }

  Widget _button(IconData icon, String label, int steps, bool enabled) => GestureDetector(
        onLongPressStart: (_) {
          _hold?.cancel();
          _change(steps);
          _hold = Timer.periodic(const Duration(milliseconds: 300), (_) => _change(steps));
        },
        onLongPressEnd: (_) => _hold?.cancel(),
        onLongPressCancel: () => _hold?.cancel(),
        child: PlainIconButton(icon, label, enabled ? () => _change(steps) : null),
      );

  @override
  Widget build(BuildContext context) {
    final v = widget.value.value;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _button(Icons.remove, '줄이기', -1, v > widget.setting.min),
        SizedBox(
          width: 56,
          child: Text(widget.percent ? '${(v * 100).round()}%' : v.toStringAsFixed(1),
              textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleSmall),
        ),
        _button(Icons.add, '키우기', 1, v < widget.setting.max),
      ],
    );
  }
}
