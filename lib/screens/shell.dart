import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../widgets/ifee_mascot.dart';
import '../state/cook_session_provider.dart';
import 'cook_tab_screen.dart';
import 'drinks_screen.dart';
import 'home_screen.dart';
import 'planner_screen.dart';
import 'profile_screen.dart';

/// Bottom nav: Home, Planner, Cook, Drinks, Saved.
class Shell extends StatefulWidget {
  const Shell({super.key, this.initialTab = 0});
  final int initialTab;

  static void goToTab(BuildContext context, int tab) => context.findAncestorStateOfType<_ShellState>()?.setTab(tab);

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late int _tab = widget.initialTab;
  final _visited = <int>{};

  void setTab(int t) => setState(() => _tab = t);

  @override
  Widget build(BuildContext context) {
    _visited.add(_tab);
    final cooking = context.watch<CookSessionProvider>().active;
    const pages = [HomeScreen(), PlannerScreen(), CookTabScreen(), DrinksScreen(), ProfileScreen()];
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [for (var i = 0; i < pages.length; i++) _visited.contains(i) ? pages[i] : const SizedBox.shrink()],
      ),
      bottomNavigationBar: _FloatingNav(tab: _tab, cooking: cooking, onTap: setTab),
    );
  }
}

/// Floating white pill nav: Home · Planner · [Ifee → Cook] · Drinks · Saved.
class _FloatingNav extends StatelessWidget {
  const _FloatingNav({required this.tab, required this.cooking, required this.onTap});
  final int tab;
  final bool cooking;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final items = [
      (0, Icons.home_rounded, Icons.home_outlined, context.tr('nav_home')),
      (1, Icons.calendar_month_rounded, Icons.calendar_month_outlined, context.tr('nav_planner')),
      (3, Icons.local_cafe_rounded, Icons.local_cafe_outlined, context.tr('nav_drinks')),
      (4, Icons.bookmark_rounded, Icons.bookmark_border_rounded, context.tr('nav_saved')),
    ];
    Widget item((int, IconData, IconData, String) it) {
      final (i, on, off, label) = it;
      final active = tab == i;
      return Expanded(
        child: Semantics(
          button: true,
          selected: active,
          label: label,
          child: InkWell(
            borderRadius: BorderRadius.circular(Ds.rPill),
            onTap: () => onTap(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 9),
              padding: EdgeInsets.symmetric(horizontal: active ? 8 : 4),
              decoration: BoxDecoration(
                color: active ? Ds.blue.withValues(alpha: 0.12) : Colors.transparent,
                borderRadius: BorderRadius.circular(Ds.rPill),
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(active ? on : off, size: 21, color: active ? Ds.blue : Ds.grey),
                if (active) ...[
                  const SizedBox(width: 3),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label.toUpperCase(),
                          maxLines: 1,
                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: Ds.blue)),
                    ),
                  ),
                ],
              ]),
            ),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: SizedBox(
          height: 78,
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
            Container(
              height: 64,
              decoration: BoxDecoration(
                color: t.colorScheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(40),
                boxShadow: [
                  BoxShadow(color: Ds.navy.withValues(alpha: 0.10), blurRadius: 30, offset: const Offset(0, 10)),
                ],
              ),
              child: Row(children: [
                item(items[0]),
                item(items[1]),
                const SizedBox(width: 72),
                item(items[2]),
                item(items[3]),
              ]),
            ),
            Positioned(
              top: 0,
              child: Semantics(
                button: true,
                selected: tab == 2,
                label: context.tr('nav_cook'),
                child: GestureDetector(
                  onTap: () => onTap(2),
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: Ds.blueGradient,
                      border: Border.all(color: Colors.white, width: 4),
                      boxShadow: [BoxShadow(color: Ds.blue.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 8))],
                    ),
                    child: Stack(alignment: Alignment.center, children: [
                      const IfeeMascot(pose: IfeePose.face, dimension: 54, animate: false),
                      if (cooking)
                        Positioned(
                          right: 2,
                          top: 2,
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(color: Ds.badgeRed, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
