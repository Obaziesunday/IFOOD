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
import 'shopping_list_screen.dart';
import 'shell.dart';
import '../widgets/v23_home_cards.dart';

void openCountry(BuildContext context, Country c, {String? search}) {
  context.read<SettingsProvider>().selectCountry(c.id);
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => CountryDetailScreen(countryId: c.id, initialSearch: search),
    ),
  );
}

/// Save / Saved pill: black "SAVE" with a bookmark, red "SAVED" once saved.
class SavePill extends StatelessWidget {
  const SavePill({super.key, required this.recipeId});
  final String recipeId;
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final saved = lib.isSaved(recipeId);
    return Material(
      color: saved ? Ds.red : Ds.ink,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () async {
          if (saved || await requireLogin(context, 'login_reason_save')) lib.toggleSaved(recipeId);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Text(context.tr(saved ? 'saved' : 'save').toUpperCase(),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, letterSpacing: 1.2, fontSize: 13)),
          ]),
        ),
      ),
    );
  }
}

/// Cream search pill "What would you like to cook?" + basket (grocery list).
class CreamSearchBar extends StatelessWidget {
  const CreamSearchBar({super.key});
  @override
  Widget build(BuildContext context) {
    final hint = context.tr('what_would_you_like_to_cook');
    void search() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchScreen()));
    return Row(children: [
      Expanded(
        child: Semantics(
          button: true,
          label: hint,
          excludeSemantics: true,
          onTap: search,
          child: Material(
            color: Ds.creamDeep,
            shape: const StadiumBorder(),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: search,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
                child: Row(children: [
                  const Icon(Icons.search_rounded, color: Ds.ink),
                  const SizedBox(width: 12),
                  Expanded(child: Text(hint, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Ds.grey, fontSize: 15.5))),
                ]),
              ),
            ),
          ),
        ),
      ),
      IconButton(
        tooltip: context.tr('shopping_list'),
        icon: const Icon(Icons.shopping_cart_outlined, color: Ds.ink, size: 28),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ShoppingListScreen())),
      ),
    ]);
  }
}

/// Pill tabs: For You · Discover · Saved (active = solid black).
class PillTabs extends StatelessWidget {
  const PillTabs({super.key, required this.labels, required this.active, required this.onTap});
  final List<String> labels;
  final int active;
  final ValueChanged<int> onTap;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (var i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Semantics(
                button: true,
                selected: i == active,
                child: Material(
                  color: i == active ? Ds.ink : Ds.creamDeep,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => onTap(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                      child: Text(labels[i],
                          style: TextStyle(color: i == active ? Colors.white : Ds.ink, fontWeight: FontWeight.w600, fontSize: 15)),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// Home, top to bottom: header · search · stats · Continue Cooking · For You Today ·
/// Explore Countries · Fridge / Rescue / Budget · Discover.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<(Recipe, int)> _forYou = const [];
  List<(Country, List<Recipe>)> _countries = const [];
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
    final top = taste.orderCountries(content.countries.map((c) => c.id).toList()).take(3).map(content.country).whereType<Country>();
    final countries = <(Country, List<Recipe>)>[];
    for (final c in top) {
      final all = (await content.countryDishes(c.id)).where((r) => !r.isDrink);
      // Show dishes that have a real photo first (keeping their order).
      final foods = [...all.where((r) => r.imageUrl.isNotEmpty), ...all.where((r) => r.imageUrl.isEmpty)];
      countries.add((c, foods.take(4).toList()));
    }
    if (!mounted) return;
    setState(() {
      _forYou = picks;
      _countries = countries;
    });
  }

  @override
  Widget build(BuildContext context) {
    final n = context.read<ContentProvider>().countries.length;
    return ColoredBox(
      color: Ds.cream,
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: Ds.ink,
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
            const _Header(),
            const SizedBox(height: 14),
            const CreamSearchBar(),
            const SizedBox(height: 14),
            PillTabs(
              labels: [context.tr('tab_for_you'), context.tr('tab_discover'), context.tr('nav_saved')],
              active: 0,
              onTap: (i) {
                if (i == 1) Shell.goToTab(context, Shell.countries);
                if (i == 2) Shell.goToTab(context, Shell.saved);
              },
            ),
            const SizedBox(height: 18),
            const _Stats(),
            const _ContinueCooking(),
            const V23HomeCards(),
            // For You Today: "Recipe of the day" hero + a row of large photo cards.
            const SizedBox(height: 26),
            Text(context.tr('for_you_today').toUpperCase(), style: Ds.redLabel),
            const SizedBox(height: 12),
            if (_forYou.isEmpty)
              const Padding(padding: EdgeInsets.all(30), child: Center(child: IfeeLoading(size: IfeeSize.small)))
            else ...[
              _HeroPick(recipe: _forYou.first.$1, match: _forYou.first.$2),
              _Title(context.tr('more_for_you'), onSeeAll: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchScreen()))),
              SizedBox(
                height: 262,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _forYou.length - 1,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (_, i) => MatchCard(recipe: _forYou[i + 1].$1, match: _forYou[i + 1].$2),
                ),
              ),
            ],
            // Explore Countries, as pastel collection cards.
            _Title(context.tr('explore_countries'), sub: context.tr('explore_countries_sub'), onSeeAll: () => Shell.goToTab(context, Shell.countries)),
            for (var i = 0; i < _countries.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: CollectionCard(country: _countries[i].$1, dishes: _countries[i].$2, color: Ds.pastels[i % Ds.pastels.length]),
              ),
            const SizedBox(height: 8),
            const _FeatureRow(),
            const SizedBox(height: 22),
            // Discover
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: Ds.blush, borderRadius: BorderRadius.circular(Ds.rHero)),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(context.tr('discover'), style: Ds.redLabel),
                    const SizedBox(height: 6),
                    Text(context.tr('discover_taste_world'), style: Ds.serif(22)),
                    const SizedBox(height: 14),
                    FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                      onPressed: () => Shell.goToTab(context, Shell.countries),
                      child: Text(context.tr('explore_n_countries', {'n': n})),
                    ),
                  ]),
                ),
                const SizedBox(width: 12),
                // Three real dish photos from around the world.
                SizedBox(
                  width: 124,
                  height: 104,
                  child: Stack(children: [
                    for (final (i, r) in _photoDishes().indexed)
                      Positioned(
                        left: i * 30.0,
                        top: i.isEven ? 0 : 22,
                        child: Container(
                          decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2), borderRadius: BorderRadius.circular(14)),
                          child: FoodImage(recipe: r, width: 62, height: 78, radius: 12),
                        ),
                      ),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

extension on _HomeScreenState {
  /// Up to 3 dishes with real photos (For You picks first, then the cuisines shown).
  List<Recipe> _photoDishes() => [
        ..._forYou.map((e) => e.$1),
        for (final c in _countries) ...c.$2,
      ].where((r) => r.imageUrl.isNotEmpty).toSet().take(3).toList();
}

class _Title extends StatelessWidget {
  const _Title(this.text, {this.sub, this.onSeeAll});
  final String text;
  final String? sub;
  final VoidCallback? onSeeAll;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(0, 28, 0, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(text, style: Ds.serif(24))),
            if (onSeeAll != null)
              InkWell(
                onTap: onSeeAll,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Text(context.tr('see_all'), style: const TextStyle(color: Ds.red, fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
          ]),
          if (sub != null) ...[
            const SizedBox(height: 4),
            Text(sub!, style: const TextStyle(color: Ds.grey, fontSize: 15)),
          ],
        ]),
      );
}

/// Header: date · bell · saved / "Good morning, Name" / "What are we cooking today?" / avatar.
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
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text(formattedDate(context, now).toUpperCase(), style: Ds.redLabel),
        const Spacer(),
        IconButton(
          tooltip: context.tr('updates'),
          color: Ds.ink,
          onPressed: () => showUpdatesSheet(context),
          icon: Badge(
            isLabelVisible: badge > 0,
            backgroundColor: Ds.red,
            label: Text('$badge'),
            child: const Icon(Icons.notifications_none_rounded),
          ),
        ),
        IconButton(
          tooltip: context.tr('saved'),
          color: Ds.ink,
          icon: const Icon(Icons.bookmark_border_rounded),
          onPressed: () => Shell.goToTab(context, Shell.saved),
        ),
      ]),
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.tr(greetingKey(now), {'name': name}), style: Ds.serif(32, height: 1.1)),
            const SizedBox(height: 8),
            Text(context.tr('what_are_we_cooking'), style: const TextStyle(color: Ds.ink, fontSize: 16)),
            const SizedBox(height: 4),
            Text(context.tr('ai_picks_line'), style: const TextStyle(color: Ds.grey, fontSize: 14)),
          ]),
        ),
        Container(
          width: 104,
          height: 104,
          decoration: const BoxDecoration(shape: BoxShape.circle, color: Ds.peach),
          child: const IfeeIcon(pose: IfeePose.waving, dimension: 104),
        ),
      ]),
    ]);
  }
}

/// Dishes Cooked · Countries Cooked N of 195 · Streak.
class _Stats extends StatelessWidget {
  const _Stats();
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final total = context.read<ContentProvider>().countries.length;
    final streak = cookingStreak(lib);
    Widget cell(String label, String value) => Expanded(
          child: Column(children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: Ds.serif(24))),
            const SizedBox(height: 2),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Ds.grey, fontSize: 12.5)),
          ]),
        );
    Widget line() => Container(width: 1, height: 40, color: Ds.line);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      decoration: BoxDecoration(color: Ds.creamDeep, borderRadius: BorderRadius.circular(Ds.rCard)),
      child: Row(children: [
        cell(context.tr('stat_dishes_cooked_short'), '${lib.dishesCooked}'),
        line(),
        cell(context.tr('stat_countries_cooked_short'), context.tr('n_of_m', {'n': lib.countriesCooked.length, 'm': total})),
        line(),
        cell(context.tr('stat_streak'), context.tr('n_day', {'n': streak})),
      ]),
    );
  }
}

/// Continue Cooking: the live dish with progress % and Resume (or your last / a first dish).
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
    final cooked = live == null && lib.history.any((h) => h.recipeId == r.id);
    final pct = live != null ? (session.progress * 100).round() : 0;
    void go() => live != null
        ? Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const CookModeScreen()))
        : startCooking(context, r);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Title(context.tr('continue_cooking'), onSeeAll: () => Shell.goToTab(context, Shell.chef)),
      Material(
        color: Ds.creamDeep,
        borderRadius: BorderRadius.circular(Ds.rCard),
        child: InkWell(
          borderRadius: BorderRadius.circular(Ds.rCard),
          onTap: go,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              FoodImage(recipe: r, width: 92, height: 92, radius: 14, emojiSize: 40),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.localizedTitle(context.lang),
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Ds.ink, fontSize: 17, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text('${country?.localizedName(context.lang) ?? ''} • ${timeLabel(context, r.totalMin)}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Ds.grey, fontSize: 13.5)),
                  const SizedBox(height: 3),
                  Text(
                    live != null && session.step != null
                        ? '${context.tr('step_x_of_y', {'x': session.stepIndex + 1, 'y': r.steps.length})} • ${shortStep(session.step!)}'
                        : context.tr(cooked ? 'cook_again_line' : 'ready_when_you_are'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Ds.grey, fontSize: 13.5),
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    if (live != null) ...[
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(value: session.progress, minHeight: 5, color: Ds.ink, backgroundColor: Ds.line),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('$pct%', style: const TextStyle(color: Ds.ink, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 8),
                    ] else
                      const Spacer(),
                    FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 18)),
                      onPressed: go,
                      child: Text(context.tr(live != null ? 'resume' : (cooked ? 'cook_again' : 'start'))),
                    ),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// "Recipe of the day"-style hero: full-width photo, SAVE pill, serif title, country, description.
class _HeroPick extends StatelessWidget {
  const _HeroPick({required this.recipe, required this.match});
  final Recipe recipe;
  final int match;
  @override
  Widget build(BuildContext context) {
    final r = recipe;
    final country = context.read<ContentProvider>().country(r.countryId);
    final desc = r.description.isNotEmpty ? r.description : r.story;
    return Material(
      color: Ds.creamDeep,
      borderRadius: BorderRadius.circular(Ds.rHero),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openRecipe(context, r),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Stack(children: [
            FoodImage(recipe: r, height: 230, radius: 0, emojiSize: 90),
            Positioned(left: 14, top: 14, child: MatchBadge(match)),
            Positioned(right: 14, bottom: 14, child: SavePill(recipeId: r.id)),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.localizedTitle(context.lang), style: Ds.serif(26)),
              const SizedBox(height: 6),
              Text('${country?.localizedName(context.lang) ?? ''} • ${timeLabel(context, r.totalMin)}',
                  style: const TextStyle(color: Ds.ink, fontSize: 15, fontWeight: FontWeight.w600)),
              if (desc.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(desc, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Ds.grey, fontSize: 15.5, height: 1.45)),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

/// "Weeknight winners"-style card: large rounded photo, Match %, title, time • difficulty.
class MatchCard extends StatelessWidget {
  const MatchCard({super.key, required this.recipe, required this.match, this.width = 190});
  final Recipe recipe;
  final int match;
  final double width;
  @override
  Widget build(BuildContext context) {
    final r = recipe;
    final label = dishLabelKey(r);
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(Ds.rCard),
        onTap: () => openRecipe(context, r),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(children: [
            FoodImage(recipe: r, height: 180, width: width, radius: Ds.rCard, emojiSize: 64),
            Positioned(left: 8, top: 8, child: MatchBadge(match)),
          ]),
          const SizedBox(height: 8),
          Text(r.localizedTitle(context.lang),
              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Ds.ink, fontSize: 15.5, fontWeight: FontWeight.w600, height: 1.2)),
          const SizedBox(height: 2),
          Text(
            [timeLabel(context, r.totalMin), context.tr(_diff(r)), if (label != null) context.tr(label)].join(' • '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Ds.grey, fontSize: 12.5),
          ),
        ]),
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
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Text(context.tr('n_match', {'n': match}), style: const TextStyle(color: Ds.ink, fontSize: 11.5, fontWeight: FontWeight.w700)),
      );
}

/// Pastel collection card: title, subtitle, row of dish photos → Country page.
class CollectionCard extends StatelessWidget {
  const CollectionCard({super.key, required this.country, required this.dishes, required this.color});
  final Country country;
  final List<Recipe> dishes;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final c = country;
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(Ds.rHero),
      child: InkWell(
        borderRadius: BorderRadius.circular(Ds.rHero),
        onTap: () => openCountry(context, c),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${c.flagEmoji}  ${context.tr('cuisine_of', {'adjective': c.adjective})}',
                style: const TextStyle(color: Ds.ink, fontSize: 19, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(countryDishLine(context, c), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Ds.grey, fontSize: 14.5)),
            if (dishes.isNotEmpty) ...[
              const SizedBox(height: 14),
              Row(children: [
                for (var i = 0; i < 4; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: i < dishes.length
                        ? AspectRatio(
                            aspectRatio: 1.1,
                            child: DecoratedBox(
                              decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2), borderRadius: BorderRadius.circular(16)),
                              child: FoodImage(recipe: dishes[i], radius: 14, emojiSize: 30),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ]),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Fridge To Feast · Rescue My Dish · Eat On A Budget — pastel cards.
class _FeatureRow extends StatelessWidget {
  const _FeatureRow();
  @override
  Widget build(BuildContext context) {
    Future<void> push(Widget w, {String? loginReason}) async {
      if (loginReason != null && !await requireLogin(context, loginReason)) return;
      if (context.mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    }

    Widget card(Color bg, IconData icon, String title, String sub, VoidCallback onTap) => Expanded(
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(Ds.rCard),
            child: InkWell(
              borderRadius: BorderRadius.circular(Ds.rCard),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 16, 10, 16),
                child: Column(children: [
                  Icon(icon, color: Ds.ink, size: 30),
                  const SizedBox(height: 10),
                  Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Ds.ink, fontSize: 14.5, fontWeight: FontWeight.w700, height: 1.2)),
                  const SizedBox(height: 4),
                  Text(sub, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(color: Ds.grey, fontSize: 12)),
                ]),
              ),
            ),
          ),
        );
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        card(Ds.peach, Icons.kitchen_outlined, context.tr('fridge_to_feast'), context.tr('fridge_card_short'),
            () => push(const FridgeScreen(), loginReason: 'login_reason_fridge')),
        const SizedBox(width: 10),
        card(Ds.mint, Icons.handyman_outlined, context.tr('rescue_my_dish'), context.tr('rescue_card_short'), () => push(const RescueScreen())),
        const SizedBox(width: 10),
        card(Ds.butter, Icons.savings_outlined, context.tr('eat_on_a_budget'), context.tr('budget_card_short'),
            () => push(const BudgetScreen(), loginReason: 'login_reason_budget')),
      ]),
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
