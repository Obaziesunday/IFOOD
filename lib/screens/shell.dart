import 'package:flutter/material.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import 'ai_chat_screen.dart';
import 'all_countries_screen.dart';
import 'allergy_screen.dart';
import 'chef_screen.dart';
import 'home_screen.dart';
import 'profile_screen.dart';
import 'saved_screen.dart';

/// App frame. One flat bottom bar on every screen:
/// Home · Countries · Chef · Ask AI · Allergies · Saved · Profile.
/// Pages opened from a tab are pushed on a nested navigator above the bar; only Cook Mode
/// and the login screens cover it (they use the root navigator).
class Shell extends StatefulWidget {
  const Shell({super.key, this.initialTab = 0});
  final int initialTab;

  static const home = 0, countries = 1, chef = 2, ai = 3, allergies = 4, saved = 5, profile = 6;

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
        backgroundColor: Ds.night,
        body: Navigator(
          key: _nav,
          onGenerateRoute: (settings) => PageRouteBuilder(settings: settings, pageBuilder: (_, _, _) => _Tabs(tab: _tabN)),
        ),
        bottomNavigationBar: _BottomBar(tab: _tab, onTap: setTab),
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
    const pages = [
      HomeScreen(),
      AllCountriesScreen(asTab: true),
      ChefScreen(),
      AiChatScreen(asTab: true),
      AllergyTab(),
      SavedScreen(),
      ProfileScreen(),
    ];
    return ValueListenableBuilder<int>(
      valueListenable: widget.tab,
      builder: (_, current, _) {
        _visited.add(current);
        return IndexedStack(
          index: current,
          children: [
            for (var i = 0; i < pages.length; i++)
              _visited.contains(i)
                  ? (i == Shell.home ? pages[i] : GradientBackground(child: pages[i]))
                  : const SizedBox.shrink(),
          ],
        );
      },
    );
  }
}

/// One flat dark bar, 7 tabs on the same baseline. Active = orange. Ask AI is a blue circle
/// with a sparkle sitting IN the bar (not raised, not floating).
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.tab, required this.onTap});
  final int tab;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    Widget item(int i, IconData icon, String label, {bool ai = false}) {
      final active = tab == i;
      final color = active ? Ds.orange : Ds.nightText;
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
              SizedBox(
                height: 30,
                child: ai
                    ? Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: Ds.blueGradient,
                          border: active ? Border.all(color: Ds.orange, width: 1.5) : null,
                        ),
                        child: const Icon(Icons.auto_awesome_rounded, size: 17, color: Colors.white),
                      )
                    : Icon(icon, size: 24, color: color),
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label,
                    maxLines: 1,
                    style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color: ai && !active ? const Color(0xFF7FA8FF) : color)),
              ),
            ]),
          ),
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(
        color: Ds.night,
        border: Border(top: BorderSide(color: Ds.nightLine)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(children: [
            item(Shell.home, Icons.home_rounded, context.tr('nav_home')),
            item(Shell.countries, Icons.public_rounded, context.tr('nav_countries')),
            item(Shell.chef, Icons.soup_kitchen_outlined, context.tr('nav_chef')),
            item(Shell.ai, Icons.auto_awesome_rounded, context.tr('nav_ask_ai'), ai: true),
            item(Shell.allergies, Icons.verified_user_outlined, context.tr('nav_allergies')),
            item(Shell.saved, Icons.bookmark_border_rounded, context.tr('nav_saved')),
            item(Shell.profile, Icons.person_outline_rounded, context.tr('nav_profile')),
          ]),
        ),
      ),
    );
  }
}
