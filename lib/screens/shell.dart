import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../state/cook_session_provider.dart';
import '../widgets/ifee_icon.dart';
import 'ai_chat_screen.dart';
import 'all_countries_screen.dart';
import 'home_screen.dart';
import 'planner_screen.dart';
import 'profile_screen.dart';

/// App frame. The bottom bar (Home · Countries · Ifee AI · Planner · Profile) stays on every
/// screen: pages opened from a tab are pushed on a nested navigator above it. Only Cook Mode
/// and the login screens cover it (they use the root navigator).
class Shell extends StatefulWidget {
  const Shell({super.key, this.initialTab = 0});
  final int initialTab;

  static const home = 0, countries = 1, ai = 2, planner = 3, profile = 4;

  static void goToTab(BuildContext context, int tab) => context.findAncestorStateOfType<_ShellState>()?.setTab(tab);

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late final _tabN = ValueNotifier<int>(widget.initialTab);
  int get _tab => _tabN.value;
  final _nav = GlobalKey<NavigatorState>();

  void setTab(int t) {
    _nav.currentState?.popUntil((r) => r.isFirst);
    setState(() => _tabN.value = t);
  }

  @override
  void dispose() {
    _tabN.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cooking = context.watch<CookSessionProvider>().active;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = _nav.currentState;
        if (nav != null && nav.canPop()) {
          nav.pop();
        } else if (_tab != Shell.home) {
          setTab(Shell.home);
        }
      },
      child: Scaffold(
        body: Navigator(
          key: _nav,
          onGenerateRoute: (settings) => PageRouteBuilder(
            settings: settings,
            pageBuilder: (_, _, _) => _Tabs(tab: _tabN),
          ),
        ),
        bottomNavigationBar: _BottomBar(tab: _tab, cooking: cooking, onTap: setTab),
      ),
    );
  }
}

class _Tabs extends StatefulWidget {
  const _Tabs({required this.tab});
  final ValueNotifier<int> tab;
  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> {
  final _visited = <int>{};

  @override
  Widget build(BuildContext context) {
    const pages = [HomeScreen(), AllCountriesScreen(asTab: true), AiChatScreen(asTab: true), PlannerScreen(), ProfileScreen()];
    return GradientBackground(
      child: ValueListenableBuilder<int>(
        valueListenable: widget.tab,
        builder: (_, current, _) {
          _visited.add(current);
          return IndexedStack(
            index: current,
            children: [for (var i = 0; i < pages.length; i++) _visited.contains(i) ? pages[i] : const SizedBox.shrink()],
          );
        },
      ),
    );
  }
}

/// White bar with 5 labelled tabs; the centre one is a big blue circle with Ifee (Ask IFOOD AI).
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.tab, required this.cooking, required this.onTap});
  final int tab;
  final bool cooking;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget item(int i, IconData on, IconData off, String label) {
      final active = tab == i;
      final color = active ? Ds.blue : Ds.grey;
      return Expanded(
        child: Semantics(
          button: true,
          selected: active,
          label: label,
          excludeSemantics: true,
          onTap: () => onTap(i),
          child: InkWell(
            onTap: () => onTap(i),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(active ? on : off, size: 24, color: color),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label,
                    maxLines: 1,
                    style: TextStyle(fontSize: 11, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: color)),
              ),
            ]),
          ),
        ),
      );
    }

    final aiLabel = context.tr('nav_ifee_ai');
    return Container(
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerLowest,
        boxShadow: [BoxShadow(color: Ds.navy.withValues(alpha: 0.08), blurRadius: 20, offset: const Offset(0, -4))],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 66,
          child: Row(children: [
            item(Shell.home, Icons.home_rounded, Icons.home_outlined, context.tr('nav_home')),
            item(Shell.countries, Icons.public_rounded, Icons.public_outlined, context.tr('nav_countries')),
            Expanded(
              child: Semantics(
                button: true,
                selected: tab == Shell.ai,
                label: aiLabel,
                excludeSemantics: true,
                onTap: () => onTap(Shell.ai),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTap(Shell.ai),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Transform.translate(
                      offset: const Offset(0, -10),
                      child: Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: Ds.blueGradient,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: [BoxShadow(color: Ds.blue.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 6))],
                        ),
                        child: Stack(alignment: Alignment.center, children: [
                          const IfeeIcon(faceOnly: true, dimension: 46),
                          if (cooking)
                            Positioned(
                              right: 0,
                              top: 0,
                              child: Container(
                                width: 13,
                                height: 13,
                                decoration: BoxDecoration(
                                    color: Ds.badgeRed, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                              ),
                            ),
                        ]),
                      ),
                    ),
                    Transform.translate(
                      offset: const Offset(0, -8),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(aiLabel,
                            maxLines: 1,
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: tab == Shell.ai ? FontWeight.w700 : FontWeight.w500,
                                color: tab == Shell.ai ? Ds.blue : Ds.grey)),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
            item(Shell.planner, Icons.calendar_month_rounded, Icons.calendar_month_outlined, context.tr('nav_planner')),
            item(Shell.profile, Icons.person_rounded, Icons.person_outline_rounded, context.tr('nav_profile')),
          ]),
        ),
      ),
    );
  }
}
