import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/country.dart';
import '../models/recipe.dart';
import '../services/auth_service.dart';
import '../services/dish_facts.dart';
import '../state/allergy_provider.dart';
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
import 'allergy_screen.dart';
import 'budget_screen.dart';
import 'cook_mode_screen.dart';
import 'cook_tab_screen.dart';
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

/// The 5 feature tabs under the search bar (they filter Home).
enum HomeFeature {
  fridge('fridge_to_feast', 'fridge_card_sub', IfeePose.fridge),
  budget('eat_on_a_budget', 'budget_card_sub', IfeePose.bowl),
  rescue('rescue_my_dish', 'rescue_card_sub', IfeePose.rescue),
  allergies('check_my_allergies', 'allergy_card_sub', IfeePose.allergies),
  ai('ask_ifood_ai', 'ai_card_sub', IfeePose.waving);

  const HomeFeature(this.titleKey, this.subKey, this.pose);
  final String titleKey, subKey;
  final IfeePose pose;

  Future<void> open(BuildContext context) async {
    Future<void> push(Widget w, {String? loginReason}) async {
      if (loginReason != null && !await requireLogin(context, loginReason)) return;
      if (context.mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    }

    switch (this) {
      case HomeFeature.fridge:
        return push(const FridgeScreen(), loginReason: 'login_reason_fridge');
      case HomeFeature.budget:
        return push(const BudgetScreen(), loginReason: 'login_reason_budget');
      case HomeFeature.rescue:
        return push(const RescueScreen());
      case HomeFeature.allergies:
        return openAllergyCheck(context);
      case HomeFeature.ai:
        Shell.goToTab(context, Shell.ai);
    }
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  HomeFeature? _feature;
  List<Recipe> _popular = const [];
  List<Recipe> _signatures = const [];
  List<Recipe> _budget = const [];
  String? _loadedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.watch<SettingsProvider>();
    final taste = context.watch<TasteProvider>();
    final key = '${s.location}|${taste.weights.hashCode}';
    if (key != _loadedFor) {
      _loadedFor = key;
      _load();
    }
  }

  /// Countries in the order this cook likes them (curated launch countries first).
  List<Country> _topCountries() {
    final content = context.read<ContentProvider>();
    final taste = context.read<TasteProvider>();
    return taste.orderCountries(content.countries.map((c) => c.id).toList()).map(content.country).whereType<Country>().toList();
  }

  Future<void> _load() async {
    final content = context.read<ContentProvider>();
    final s = context.read<SettingsProvider>();
    final taste = context.read<TasteProvider>();

    // Signature This Week: one Signature dish per top country.
    final sigIds = [for (final c in _topCountries().take(10)) ?c.signatureDishId];
    final signatures = await content.recipes(sigIds);

    // Popular This Week: what's trending where you live, then Signature dishes.
    final tr = await content.repo.trending(s.location);
    final popular = [...await content.recipes(tr.recipeIds)];
    for (final r in signatures) {
      if (popular.length >= 10) break;
      if (!popular.any((p) => p.id == r.id)) popular.add(r);
    }
    popular.sort((a, b) => taste.score(b).compareTo(taste.score(a)));

    final budget = [...popular, ...signatures].where((r) => isBudget(r, s.location)).toSet().take(10).toList();
    if (!mounted) return;
    setState(() {
      _signatures = signatures;
      _popular = popular;
      _budget = budget;
    });
  }

  @override
  Widget build(BuildContext context) {
    final content = context.watch<ContentProvider>();
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: _Header()),
            SliverPersistentHeader(
              pinned: true,
              delegate: _FeatureTabsDelegate(
                selected: _feature,
                onTap: (f) => setState(() => _feature = _feature == f ? null : f),
              ),
            ),
            if (_feature != null) ...[
              SliverToBoxAdapter(
                child: _FeaturePanel(feature: _feature!, budgetDishes: _budget),
              ),
            ] else ...[
              const SliverToBoxAdapter(child: StatsRow(padding: EdgeInsets.fromLTRB(20, 4, 20, 0))),
              const SliverToBoxAdapter(child: _FeatureGrid()),
              SliverToBoxAdapter(child: _ContinueCooking(popular: _popular)),
              if (_signatures.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: _SectionTitle(
                    context.tr('signature_this_week'),
                    action: context.tr('view_all_arrow'),
                    onAction: () => Shell.goToTab(context, Shell.countries),
                  ),
                ),
                SliverToBoxAdapter(child: _DishRow(recipes: _signatures, showCountry: true)),
              ],
              SliverToBoxAdapter(
                child: _SectionTitle(
                  context.tr('explore_countries'),
                  action: context.tr('view_all_n_arrow', {'n': content.countries.length}),
                  onAction: () => Shell.goToTab(context, Shell.countries),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                sliver: SliverList.separated(
                  itemCount: _topCountries().take(6).length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (ctx, i) => CountryRow(country: _topCountries()[i]),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Deep blue header: date · Saved · Bell / greeting + Ifee / ONE search bar with Ask IFOOD AI.
class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final auth = context.watch<AuthService>();
    context.watch<LibraryProvider>();
    context.watch<CookSessionProvider>();
    context.watch<PlannerProvider>();
    final now = DateTime.now();
    final name = auth.displayName.isNotEmpty ? auth.displayName.split(' ').first : context.tr('chef');
    final badge = updates(context).length;
    const white = Colors.white;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      decoration: BoxDecoration(
        gradient: Ds.blueGradient,
        borderRadius: BorderRadius.circular(Ds.rHero),
        boxShadow: [BoxShadow(color: Ds.blueDeep.withValues(alpha: 0.25), blurRadius: 24, offset: const Offset(0, 10))],
      ),
      padding: const EdgeInsets.fromLTRB(18, 8, 8, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // (1) Top bar: date left, Saved + Bell right.
          Row(
            children: [
              CapsLabel(formattedDate(context, now), color: white.withValues(alpha: 0.85)),
              const Spacer(),
              IconButton(
                tooltip: context.tr('saved'),
                color: white,
                icon: const Icon(Icons.bookmark_border_rounded),
                onPressed: () => Shell.goToTab(context, Shell.profile),
              ),
              IconButton(
                tooltip: context.tr('updates'),
                color: white,
                onPressed: () => showUpdatesSheet(context),
                icon: Badge(
                  isLabelVisible: badge > 0,
                  backgroundColor: Ds.badgeRed,
                  label: Text('$badge'),
                  child: const Icon(Icons.notifications_none_rounded),
                ),
              ),
            ],
          ),
          // (2) Greeting + ONE waving Ifee.
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr(greetingKey(now), {'name': name}).replaceAll('\n', ' '),
                      style: t.textTheme.headlineSmall?.copyWith(color: white, fontWeight: FontWeight.w700, height: 1.15),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      context.tr('what_to_cook_today'),
                      style: t.textTheme.bodyLarge?.copyWith(color: white.withValues(alpha: 0.9)),
                    ),
                  ],
                ),
              ),
              const IfeeIcon(pose: IfeePose.waving, dimension: 96),
            ],
          ),
          const SizedBox(height: 12),
          // (3) ONE search bar with "Ask IFOOD AI" inside.
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Container(
              height: 54,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Ds.rPill)),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      button: true,
                      label: context.tr('search_everything_hint'),
                      excludeSemantics: true,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchScreen())),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(Ds.rPill),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchScreen())),
                        child: Row(
                          children: [
                            const SizedBox(width: 16),
                            const Icon(Icons.search_rounded, color: Ds.grey),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                context.tr('search_everything_hint'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Ds.grey, fontSize: 14),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Ds.blue,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(0, 42),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rPill)),
                      ),
                      onPressed: () => Shell.goToTab(context, Shell.ai),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                      label: Text(
                        context.tr('ask_ifood_ai_short'),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// (5) Sticky feature tabs: active = blue pill, inactive = dark grey pill.
class _FeatureTabsDelegate extends SliverPersistentHeaderDelegate {
  _FeatureTabsDelegate({required this.selected, required this.onTap});
  final HomeFeature? selected;
  final ValueChanged<HomeFeature> onTap;

  @override
  double get minExtent => 60;
  @override
  double get maxExtent => 60;

  @override
  bool shouldRebuild(_FeatureTabsDelegate old) => old.selected != selected;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final pinned = overlapsContent || shrinkOffset > 0;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: pinned ? (dark ? const Color(0xFF121A2B) : Ds.bg) : Colors.transparent,
      child: SizedBox.expand(
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          children: [
            for (final f in HomeFeature.values)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Semantics(
                  button: true,
                  selected: selected == f,
                  child: Material(
                    color: selected == f ? Ds.blue : Ds.pillGrey,
                    borderRadius: BorderRadius.circular(Ds.rPill),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(Ds.rPill),
                      onTap: () => onTap(f),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Center(
                          child: Text(
                            context.tr(f.titleKey),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13.5),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// (6) 2×2 grid: Fridge · Budget · Rescue · Allergies — icon, title, 1 line, "Open →".
class _FeatureGrid extends StatelessWidget {
  const _FeatureGrid();
  @override
  Widget build(BuildContext context) {
    const grid = [HomeFeature.fridge, HomeFeature.budget, HomeFeature.rescue, HomeFeature.allergies];
    Widget cell(HomeFeature f) => Expanded(child: FeatureCard(feature: f));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Column(
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [cell(grid[0]), const SizedBox(width: 12), cell(grid[1])],
            ),
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [cell(grid[2]), const SizedBox(width: 12), cell(grid[3])],
            ),
          ),
        ],
      ),
    );
  }
}

class FeatureCard extends StatelessWidget {
  const FeatureCard({super.key, required this.feature});
  final HomeFeature feature;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SoftCard(
      onTap: () => feature.open(context),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IfeeIcon(pose: feature.pose, dimension: 64),
          const SizedBox(height: 8),
          Text(context.tr(feature.titleKey), style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(
            context.tr(feature.subKey),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.textTheme.bodySmall?.copyWith(color: Ds.grey),
          ),
          const SizedBox(height: 8),
          Text(
            context.tr('open_arrow'),
            style: const TextStyle(color: Ds.blue, fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// What Home shows when a feature tab is selected.
class _FeaturePanel extends StatelessWidget {
  const _FeaturePanel({required this.feature, required this.budgetDishes});
  final HomeFeature feature;
  final List<Recipe> budgetDishes;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final allergies = context.watch<AllergyProvider>();
    final extra = <Widget>[];
    switch (feature) {
      case HomeFeature.fridge:
        extra.addAll([
          for (final k in ['fridge_how_1', 'fridge_how_2', 'fridge_how_3']) _Bullet(context.tr(k)),
        ]);
      case HomeFeature.budget:
        extra.addAll([
          for (final k in ['budget_how_1', 'budget_how_2', 'budget_how_3']) _Bullet(context.tr(k)),
          if (budgetDishes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(context.tr('budget_friendly_dishes'), style: t.textTheme.titleMedium),
            const SizedBox(height: 8),
            _DishRow(recipes: budgetDishes, showCountry: true, padding: EdgeInsets.zero),
          ],
        ]);
      case HomeFeature.rescue:
        extra.addAll([
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in [
                'rescue_p_salty',
                'rescue_p_burnt',
                'rescue_p_watery',
                'rescue_p_spicy',
                'rescue_p_bland',
                'rescue_p_rice_hard',
              ])
                ActionChip(label: Text(context.tr(k)), onPressed: () => feature.open(context)),
            ],
          ),
        ]);
      case HomeFeature.allergies:
        final p = allergies.profile;
        extra.addAll([
          Text(context.tr(p.isEmpty ? 'allergy_none_set' : 'allergy_your_list'), style: t.textTheme.titleSmall),
          const SizedBox(height: 6),
          if (!p.isEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final a in p.allergens) Chip(label: Text('${a.emoji} ${context.tr(a.l10nKey)}')),
                for (final c in p.custom) Chip(label: Text(c)),
              ],
            ),
        ]);
      case HomeFeature.ai:
        extra.addAll([
          for (final k in ['ai_try_1', 'ai_try_2', 'ai_try_3']) _Bullet('“${context.tr(k)}”'),
        ]);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      child: SoftCard(
        radius: Ds.rHero,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IfeeIcon(pose: feature.pose, dimension: 88),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.tr(feature.titleKey), style: t.textTheme.titleLarge),
                      const SizedBox(height: 2),
                      Text(context.tr(feature.subKey), style: t.textTheme.bodyMedium?.copyWith(color: Ds.grey)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ...extra,
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => feature.open(context),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text(context.tr('open_feature', {'feature': context.tr(feature.titleKey)})),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(Icons.check_circle_rounded, size: 18, color: Ds.blue),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 22, 10, 8),
    child: Row(
      children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
        if (action != null)
          TextButton(
            onPressed: onAction,
            child: Text(
              action!,
              style: const TextStyle(color: Ds.blue, fontWeight: FontWeight.w700),
            ),
          ),
      ],
    ),
  );
}

/// (7) Continue Cooking (live session + history) — or Popular This Week for new cooks.
class _ContinueCooking extends StatefulWidget {
  const _ContinueCooking({required this.popular});
  final List<Recipe> popular;
  @override
  State<_ContinueCooking> createState() => _ContinueCookingState();
}

class _ContinueCookingState extends State<_ContinueCooking> {
  List<Recipe> _items = const [];
  String _key = '';

  Future<void> _load() async {
    final content = context.read<ContentProvider>();
    final lib = context.read<LibraryProvider>();
    final session = context.read<CookSessionProvider>();
    final ids = <String>[
      if (session.active && session.recipe != null) session.recipe!.id,
      for (final h in lib.history) h.recipeId,
    ];
    final items = await content.recipes(ids.toSet().take(10).toList());
    if (mounted) setState(() => _items = items);
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final session = context.watch<CookSessionProvider>();
    final key = '${lib.history.length}|${session.recipe?.id}|${session.active}';
    if (key != _key) {
      _key = key;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    final started = _items.isNotEmpty;
    final list = started ? _items : widget.popular;
    if (list.isEmpty) return const SizedBox(height: 8);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(
          context.tr(started ? 'continue_cooking' : 'popular_this_week'),
          action: context.tr('view_all_arrow'),
          onAction: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => started
                  ? Scaffold(
                      appBar: AppBar(title: Text(context.tr('continue_cooking'))),
                      body: const CookTabScreen(),
                    )
                  : const SearchScreen(),
            ),
          ),
        ),
        _DishRow(
          recipes: list,
          showCountry: true,
          live: session.active ? session.recipe?.id : null,
          liveLabel: session.active && session.recipe != null
              ? context.tr('step_x_of_y', {'x': session.stepIndex + 1, 'y': session.recipe!.steps.length})
              : null,
        ),
      ],
    );
  }
}

/// Horizontal row of full dish cards: photo, name, flag + country, time.
class _DishRow extends StatelessWidget {
  const _DishRow({
    required this.recipes,
    this.showCountry = false,
    this.live,
    this.liveLabel,
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
  });
  final List<Recipe> recipes;
  final bool showCountry;
  final String? live;
  final String? liveLabel;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 238,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: padding.copyWith(bottom: 10),
      itemCount: recipes.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (ctx, i) => DishCard(recipe: recipes[i], live: recipes[i].id == live, liveLabel: liveLabel),
    ),
  );
}

class DishCard extends StatelessWidget {
  const DishCard({super.key, required this.recipe, this.live = false, this.liveLabel, this.width = 190});
  final Recipe recipe;
  final bool live;
  final String? liveLabel;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final r = recipe;
    final country = context.read<ContentProvider>().country(r.countryId);
    return SizedBox(
      width: width,
      child: SoftCard(
        padding: EdgeInsets.zero,
        onTap: () => live
            ? Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const CookModeScreen()))
            : openRecipe(context, r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                FoodImage(recipe: r, height: 136, width: width, radius: 0, emojiSize: 48),
                if (r.isSignature)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(gradient: Ds.blueGradient, borderRadius: BorderRadius.circular(20)),
                      child: Text(
                        '★ ${context.tr('badge_signature')}',
                        style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                if (live)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(color: Ds.blue, shape: BoxShape.circle),
                      child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 18),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.localizedTitle(context.lang),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${country?.flagEmoji ?? ''} ${country?.localizedName(context.lang) ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(Icons.schedule_rounded, size: 13, color: Ds.grey),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          live && liveLabel != null ? liveLabel! : timeLabel(context, r.totalMin),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.bodySmall?.copyWith(color: Ds.grey),
                        ),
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
}

/// (9) Country row: flag, name, "X dishes • Signature: [dish]" → Country Page.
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
