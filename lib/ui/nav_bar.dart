import 'package:flutter/material.dart';

import 'theme.dart';

/// Bottom bar shared by every screen: four icons, no labels, no indicator
/// animation. Settings live on the
/// home screen (top bar), not here.
class NavBar extends StatelessWidget {
  const NavBar({super.key, this.onRefresh});

  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget btn(IconData icon, String label, VoidCallback? onTap) => Expanded(
          child: Semantics(
            button: true,
            enabled: onTap != null,
            label: label,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              // Icon only; the label is for screen readers.
              child: SizedBox(
                height: 56,
                child: Icon(icon, size: 28, color: onTap == null ? cs.onSurfaceVariant : cs.onSurface),
              ),
            ),
          ),
        );
    final nav = Navigator.of(context);
    final history = NavHistory.instance;
    return Container(
      decoration: BoxDecoration(color: cs.surface, border: Border(top: BorderSide(color: cs.outline, width: 1))),
      child: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: history,
          builder: (context, _) => Row(children: [
            btn(Icons.refresh, '새로고침', onRefresh),
            btn(Icons.home, '홈', nav.canPop() ? () => history.home(context) : null),
            btn(Icons.arrow_back, '뒤로', nav.canPop() ? () => nav.maybePop() : null),
            btn(Icons.arrow_forward, '앞으로', history.canForward ? () => history.forward(context) : null),
          ]),
        ),
      ),
    );
  }
}
