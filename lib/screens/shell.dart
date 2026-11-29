import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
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
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: setTab,
        destinations: [
          NavigationDestination(
              icon: const Icon(Icons.public_outlined), selectedIcon: const Icon(Icons.public), label: context.tr('nav_home')),
          NavigationDestination(
              icon: const Icon(Icons.calendar_month_outlined),
              selectedIcon: const Icon(Icons.calendar_month),
              label: context.tr('nav_planner')),
          NavigationDestination(
            icon: Badge(isLabelVisible: cooking, child: const Icon(Icons.soup_kitchen_outlined)),
            selectedIcon: Badge(isLabelVisible: cooking, child: const Icon(Icons.soup_kitchen)),
            label: context.tr('nav_cook'),
          ),
          NavigationDestination(
              icon: const Icon(Icons.local_cafe_outlined),
              selectedIcon: const Icon(Icons.local_cafe),
              label: context.tr('nav_drinks')),
          NavigationDestination(
              icon: const Icon(Icons.favorite_border_rounded),
              selectedIcon: const Icon(Icons.favorite_rounded),
              label: context.tr('nav_saved')),
        ],
      ),
    );
  }
}
