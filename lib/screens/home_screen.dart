import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/country.dart';
import '../models/recipe.dart';
import '../services/auth_service.dart';
import '../services/picks.dart';
import '../state/content_provider.dart';
import '../state/cook_session_provider.dart';
import '../state/library_provider.dart';
import '../state/planner_provider.dart';
import '../state/settings_provider.dart';
import '../state/taste_provider.dart';
import '../widgets/food_image.dart';
import '../widgets/ifee_icon.dart';
import '../widgets/recipe_card.dart';
import 'all_countries_screen.dart';
import 'budget_screen.dart';
import 'cook_mode_screen.dart';
import 'country_detail_screen.dart';
import 'fridge_screen.dart';
import 'home_widgets.dart';
import 'login_screen.dart';
import 'rescue_screen.dart';
import 'search_screen.dart';
import 'shell.dart';

void openCountry(BuildContext context, Country c, {String? search}) {
  context.read<SettingsProvider>().selectCountry(c.id);
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => CountryDetailScreen(countryId: c.id, initialSearch: search),
    ),
  );
}

const _white = Colors.white;
const _sub = Ds.nightText;

/// Home — dark navy, top to bottom: header · search · stats · Continue Cooking · For You Today ·
/// Explore Countries · Fridge / Rescue / Budget · Discover.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<(Recipe, int)> _forYou = const [];
  List<(Country, List<String>)> _countries = const [];
  String? _loadedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.watch<SettingsProvider>();
    final taste = context.watch<TasteProvider>();
    final lib = context.watch<LibraryProvider>();
    final key = '${s.location}|${s.countryId}|${taste.weights.hashCode}|${lib.fridge.length}|${lib.myPantry.length}';
    if (key != _loadedFor) {
      _loadedFor = key;
      _load();
    }
  }

  Future<void> _load() async {
    final content = context.read<ContentProvider>();
    final taste = context.read<TasteProvider>();
    final picks = await personalPicks(context, count: 10);
    final top = taste
        .orderCountries(content.countries.map((c) => c.id).toList())
        .take(3)
        .map(content.country)
        .whereType<Country>();
    final countries = <(Country, List<String>)>[];
    for (final c in top) {
      final dishes = (await content.countryDishes(c.id)).where((r) => !r.isDrink).take(3).map((r) => r.title).toList();
      countries.add((c, dishes));
    }
    if (!mounted) return;
    setState(() {
      _forYou = picks;
      _countries = countries;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Ds.night,
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: [
              const _Header(),
              const SizedBox(height: 14),
              const _SearchBar(),
              const SizedBox(height: 14),
              const _Stats(),
              const _ContinueCooking(),
              _Title(
                context.tr('for_you_today'),
                onSeeAll: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchScreen())),
              ),
              SizedBox(
                height: 226,
                child: _forYou.isEmpty
                    ? const Center(child: IfeeLoading(size: IfeeSize.small))
                    : ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _forYou.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: (_, i) => MatchCard(
                          recipe: _forYou[i].$1,
                          match: _forYou[i].$2,
                          width: ((MediaQuery.sizeOf(context).width - 32 - 24) / 3).clamp(112.0, 180.0),
                        ),
                      ),
              ),
              _Title(context.tr('explore_countries'), onSeeAll: () => Shell.goToTab(context, Shell.countries)),
              for (var i = 0; i < _countries.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _CountryCard(country: _countries[i].$1, dishes: _countries[i].$2, big: i == 0),
                ),
              const SizedBox(height: 6),
              const _FeatureRow(),
              const SizedBox(height: 16),
              const _Discover(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dark card with a thin light border (graphic style).
class NightCard extends StatelessWidget {
  const NightCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(14), this.radius = 18});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final double radius;
  @override
  Widget build(BuildContext context) => Material(
    color: Ds.nightCard,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: const BorderSide(color: Ds.nightLine),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class _Title extends StatelessWidget {
  const _Title(this.text, {this.onSeeAll});
  final String text;
  final VoidCallback? onSeeAll;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 22, 0, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            '$text ✨',
            style: const TextStyle(color: _white, fontSize: 20, fontWeight: FontWeight.w700, fontFamily: 'Poppins'),
          ),
        ),
        if (onSeeAll != null)
          TextButton(
            onPressed: onSeeAll,
            child: Text(
              '${context.tr('see_all')} ›',
              style: const TextStyle(color: Ds.orange, fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
      ],
    ),
  );
}

/// 1. Date · bell · bookmark / "Good morning, Name" / "What are we cooking today?" / avatar.
class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    context.watch<LibraryProvider>();
    context.watch<CookSessionProvider>();
    context.watch<PlannerProvider>();
    final now = DateTime.now();
    final name = auth.displayName.isNotEmpty ? auth.displayName.split(' ').first : context.tr('chef');
    final badge = updates(context).length;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Ds.blueDeep, Color(0xFF14254D), Ds.night],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 10, 8, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CapsLabel(formattedDate(context, now), color: const Color(0xFF6E9BFF)),
              const Spacer(),
              IconButton(
                tooltip: context.tr('updates'),
                color: _white,
                onPressed: () => showUpdatesSheet(context),
                icon: Badge(
                  isLabelVisible: badge > 0,
                  backgroundColor: Ds.badgeRed,
                  label: Text('$badge'),
                  child: const Icon(Icons.notifications_none_rounded),
                ),
              ),
              IconButton(
                tooltip: context.tr('saved'),
                color: _white,
                icon: const Icon(Icons.bookmark_border_rounded),
                onPressed: () => Shell.goToTab(context, Shell.saved),
              ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${context.tr(greetingKey(now), {'name': name})} ✨',
                      style: const TextStyle(
                        color: _white,
                        fontSize: 25,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'Poppins',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(context.tr('what_are_we_cooking'), style: const TextStyle(color: _white, fontSize: 15)),
                    const SizedBox(height: 6),
                    Text(context.tr('ai_picks_line'), style: const TextStyle(color: _sub, fontSize: 13)),
                  ],
                ),
              ),
              Container(
                width: 118,
                height: 118,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF2350C8)),
                child: const IfeeIcon(pose: IfeePose.waving, dimension: 118),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 2. "Search dishes or countries..."
class _SearchBar extends StatelessWidget {
  const _SearchBar();
  @override
  Widget build(BuildContext context) {
    final hint = context.tr('search_dishes_countries');
    return Semantics(
      button: true,
      label: hint,
      excludeSemantics: true,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchScreen())),
      child: NightCard(
        radius: 28,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchScreen())),
        child: Row(
          children: [
            const Icon(Icons.search_rounded, color: _sub),
            const SizedBox(width: 10),
            Expanded(
              child: Text(hint, style: const TextStyle(color: _sub, fontSize: 15)),
            ),
          ],
        ),
      ),
    );
  }
}

/// 3. Dishes Cooked · Countries Cooked N of 195 · Streak.
class _Stats extends StatelessWidget {
  const _Stats();
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final total = context.read<ContentProvider>().countries.length;
    final streak = cookingStreak(lib);
    Widget cell(String label, String value) => Expanded(
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _sub, fontSize: 12.5),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(color: _white, fontSize: 24, fontWeight: FontWeight.w800, fontFamily: 'Poppins'),
            ),
          ),
        ],
      ),
    );
    Widget line() => Container(width: 1, height: 40, color: Ds.nightLine);
    return NightCard(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
      child: Row(
        children: [
          cell(context.tr('stat_dishes_cooked_short'), '${lib.dishesCooked}'),
          line(),
          cell(context.tr('stat_countries_cooked_short'), context.tr('n_of_m', {'n': lib.countriesCooked.length, 'm': total})),
          line(),
          cell(context.tr('stat_streak'), context.tr('n_day', {'n': streak})),
        ],
      ),
    );
  }
}

/// 4. Continue Cooking: the live dish with progress % and Resume (or your last / a first dish).
class _ContinueCooking extends StatefulWidget {
  const _ContinueCooking();
  @override
  State<_ContinueCooking> createState() => _ContinueCookingState();
}

class _ContinueCookingState extends State<_ContinueCooking> {
  Recipe? _fallback;
  String _key = '';

  Future<void> _load() async {
    final content = context.read<ContentProvider>();
    final lib = context.read<LibraryProvider>();
    Recipe? r;
    if (lib.history.isNotEmpty) r = await content.recipe(lib.history.first.recipeId);
    if (r == null && mounted) {
      final picks = await personalPicks(context, count: 1, mainsOnly: true);
      if (picks.isNotEmpty) r = picks.first.$1;
    }
    if (mounted) setState(() => _fallback = r);
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<CookSessionProvider>();
    final lib = context.watch<LibraryProvider>();
    final key = '${lib.history.length}';
    if (key != _key) {
      _key = key;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    final live = session.active ? session.recipe : null;
    final r = live ?? _fallback;
    if (r == null) return const SizedBox.shrink();
    final country = context.read<ContentProvider>().country(r.countryId);
    final kcal = r.nutrition.kcal > 0 ? ' • ${r.nutrition.kcal.round()} kcal' : '';
    final cooked = live == null && lib.history.any((h) => h.recipeId == r.id);
    final pct = live != null ? (session.progress * 100).round() : 0;
    void go() => live != null
        ? Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const CookModeScreen()))
        : startCooking(context, r);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Title(context.tr('continue_cooking'), onSeeAll: () => Shell.goToTab(context, Shell.chef)),
        NightCard(
          onTap: go,
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              FoodImage(recipe: r, width: 104, height: 104, radius: 14, emojiSize: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.localizedTitle(context.lang),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _white, fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${country?.flagEmoji ?? ''} ${country?.localizedName(context.lang) ?? ''} • ${timeLabel(context, r.totalMin)}$kcal',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _sub, fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    if (live != null && session.step != null)
                      Text(
                        '${context.tr('step_x_of_y', {'x': session.stepIndex + 1, 'y': r.steps.length})} • ${shortStep(session.step!)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _sub, fontSize: 13),
                      )
                    else
                      Text(
                        context.tr(cooked ? 'cook_again_line' : 'ready_when_you_are'),
                        style: const TextStyle(color: _sub, fontSize: 13),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (live != null) ...[
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: session.progress,
                                minHeight: 6,
                                color: Ds.orange,
                                backgroundColor: Ds.nightLine,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$pct%',
                            style: const TextStyle(color: _white, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(width: 8),
                        ] else
                          const Spacer(),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: Ds.blue,
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                          ),
                          onPressed: go,
                          child: Text(context.tr(live != null ? 'resume' : (cooked ? 'cook_again' : 'start'))),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 5. For You Today card: Match % badge, photo, name, time • difficulty, label.
class MatchCard extends StatelessWidget {
  const MatchCard({super.key, required this.recipe, required this.match, this.width = 176});
  final Recipe recipe;
  final int match;
  final double width;
  @override
  Widget build(BuildContext context) {
    final r = recipe;
    final label = dishLabelKey(r);
    return SizedBox(
      width: width,
      child: NightCard(
        padding: const EdgeInsets.all(8),
        onTap: () => openRecipe(context, r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                FoodImage(recipe: r, height: 104, width: width - 16, radius: 12, emojiSize: 44),
                Positioned(left: 6, top: 6, child: MatchBadge(match)),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.localizedTitle(context.lang),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _white, fontSize: 14.5, fontWeight: FontWeight.w700, height: 1.2),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${timeLabel(context, r.totalMin)} • ${context.tr(_diff(r))}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _sub, fontSize: 11.5),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (label != null && r.isVegetarian) const Text('🌿 ', style: TextStyle(fontSize: 13)),
                      Expanded(
                        child: Text(
                          label == null ? '' : context.tr(label),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _white, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        context.read<ContentProvider>().country(r.countryId)?.flagEmoji ?? '',
                        style: const TextStyle(fontSize: 14),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _diff(Recipe r) => switch (r.difficulty) {
    Difficulty.beginner => 'diff_easy',
    Difficulty.intermediate => 'diff_medium',
    Difficulty.chef => 'diff_hard',
  };
}

class MatchBadge extends StatelessWidget {
  const MatchBadge(this.match, {super.key});
  final int match;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(10)),
    child: Text(
      context.tr('n_match', {'n': match}),
      style: const TextStyle(color: _white, fontSize: 11, fontWeight: FontWeight.w700),
    ),
  );
}

/// 6. Country card: map thumbnail, "Japanese Cuisine", "12 dishes • Sushi, Ramen, Curry".
class _CountryCard extends StatelessWidget {
  const _CountryCard({required this.country, required this.dishes, this.big = false});
  final Country country;
  final List<String> dishes;
  final bool big;
  @override
  Widget build(BuildContext context) {
    final c = country;
    return NightCard(
      onTap: () => openCountry(context, c),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: big ? 150 : 72,
            height: big ? 84 : 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                colors: [
                  Color.lerp(c.primaryColor, Colors.white, 0.75)!,
                  Color.lerp(c.accentColor, const Color(0xFFBFD3F5), 0.6)!,
                ],
              ),
            ),
            alignment: Alignment.center,
            child: Text(big ? '🗺️ ${c.flagEmoji} ${c.heroEmoji}' : c.flagEmoji, style: TextStyle(fontSize: big ? 26 : 30)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('cuisine_of', {'adjective': c.adjective}),
                  style: const TextStyle(color: _white, fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    context.tr('n_dishes', {'n': c.dishCount}),
                    if (dishes.isNotEmpty) dishes.join(', '),
                  ].join(' • '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _sub, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 7. Three blue cards: Fridge To Feast · Rescue My Dish · Eat On A Budget.
class _FeatureRow extends StatelessWidget {
  const _FeatureRow();
  @override
  Widget build(BuildContext context) {
    Future<void> push(Widget w, {String? loginReason}) async {
      if (loginReason != null && !await requireLogin(context, loginReason)) return;
      if (context.mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    }

    Widget card(IconData icon, String title, String sub, VoidCallback onTap) => Expanded(
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Ds.blue, Ds.blueDeep],
            ),
            border: Border.all(color: const Color(0x55FFFFFF)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 14),
              child: Column(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: _white, size: 26),
                  ),
                  const SizedBox(height: 10),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      title,
                      style: const TextStyle(color: _white, fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    sub,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: const TextStyle(color: Color(0xFFDCE6FF), fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          card(
            Icons.kitchen_outlined,
            context.tr('fridge_to_feast'),
            context.tr('fridge_card_short'),
            () => push(const FridgeScreen(), loginReason: 'login_reason_fridge'),
          ),
          const SizedBox(width: 10),
          card(
            Icons.handyman_outlined,
            context.tr('rescue_my_dish'),
            context.tr('rescue_card_short'),
            () => push(const RescueScreen()),
          ),
          const SizedBox(width: 10),
          card(
            Icons.monetization_on_outlined,
            context.tr('eat_on_a_budget'),
            context.tr('budget_card_short'),
            () => push(const BudgetScreen(), loginReason: 'login_reason_budget'),
          ),
        ],
      ),
    );
  }
}

/// 8. Discover a taste of the world · map · Explore 195 Countries.
class _Discover extends StatelessWidget {
  const _Discover();
  @override
  Widget build(BuildContext context) {
    final n = context.read<ContentProvider>().countries.length;
    return NightCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('discover'),
                  style: const TextStyle(color: Ds.orange, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2),
                ),
                const SizedBox(height: 4),
                Text(
                  context.tr('discover_taste_world'),
                  style: const TextStyle(color: _white, fontSize: 18, fontWeight: FontWeight.w700, height: 1.2),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Ds.blue, minimumSize: const Size(0, 40)),
                  onPressed: () => Shell.goToTab(context, Shell.countries),
                  child: Text(context.tr('explore_n_countries', {'n': n})),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 120,
            height: 96,
            decoration: BoxDecoration(color: const Color(0xFF1C3A7A), borderRadius: BorderRadius.circular(14)),
            alignment: Alignment.center,
            child: const Stack(
              alignment: Alignment.center,
              children: [
                Text('🗺️', style: TextStyle(fontSize: 62)),
                Positioned(left: 14, top: 12, child: Text('🍜', style: TextStyle(fontSize: 18))),
                Positioned(right: 14, top: 22, child: Text('🌮', style: TextStyle(fontSize: 18))),
                Positioned(left: 40, bottom: 10, child: Text('🍛', style: TextStyle(fontSize: 18))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Country row used by Search: flag, name, "X dishes • Signature: [dish]".
class CountryRow extends StatelessWidget {
  const CountryRow({super.key, required this.country});
  final Country country;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = country;
    return SoftCard(
      onTap: () => openCountry(context, c),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: Color.lerp(c.primaryColor, Colors.white, 0.82),
            ),
            alignment: Alignment.center,
            child: Text(c.flagEmoji, style: const TextStyle(fontSize: 28)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.localizedName(context.lang), style: t.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  countryDishLine(context, c),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.bodySmall?.copyWith(color: Ds.grey),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: Ds.blue),
        ],
      ),
    );
  }
}
