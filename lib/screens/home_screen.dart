import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../widgets/ifee_icon.dart';
import '../models/country.dart';
import '../models/filters.dart';
import '../models/recipe.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/settings_provider.dart';
import '../state/taste_provider.dart';
import '../widgets/recipe_card.dart';
import 'all_countries_screen.dart';
import 'allergy_screen.dart';
import 'budget_screen.dart';
import 'country_detail_screen.dart';
import 'fridge_screen.dart';
import 'home_widgets.dart';
import 'login_screen.dart';
import 'rescue_screen.dart';
import 'pantry_search_screen.dart';

void openCountry(BuildContext context, Country c, {String? search}) {
  context.read<SettingsProvider>().selectCountry(c.id);
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => CountryDetailScreen(countryId: c.id, initialSearch: search)));
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Recipe> _popular = const [];
  List<Recipe> _recommended = const [];
  List<Recipe> _trending = const [];
  String _city = '';
  (Recipe loved, Recipe suggestion)? _because;
  String? _loadedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.watch<SettingsProvider>();
    final taste = context.watch<TasteProvider>();
    final key = '${s.countryId}|${s.location}|${taste.weights.hashCode}|${taste.lastLovedRecipeId}';
    if (key != _loadedFor) {
      _loadedFor = key;
      _load();
    }
  }

  Future<void> _load() async {
    final content = context.read<ContentProvider>();
    final s = context.read<SettingsProvider>();
    final taste = context.read<TasteProvider>();
    final repo = content.repo;
    final ordered = taste.orderCountries(content.countries.map((c) => c.id).toList());

    final popular = s.countryId == null
        ? <Recipe>[]
        : (await repo.recipes(RecipeQuery(countryId: s.countryId, filter: RecipeFilter.signature))).items;

    final rec = <Recipe>[];
    for (final cid in ordered.where((id) => content.country(id)?.signature ?? false).take(3)) {
      rec.addAll((await repo.recipes(RecipeQuery(countryId: cid, filter: RecipeFilter.signature), limit: 6)).items);
    }
    rec.sort((a, b) => taste.score(b).compareTo(taste.score(a)));

    final tr = await repo.trending(s.location);
    final trending = await content.recipes(tr.recipeIds);

    (Recipe, Recipe)? because;
    final lovedId = taste.lastLovedRecipeId;
    if (lovedId != null) {
      final loved = await content.recipe(lovedId);
      if (loved != null) {
        Recipe? sug;
        for (final id in loved.relatedRecipeIds) {
          sug = await content.recipe(id);
          if (sug != null) break;
        }
        if (sug == null) {
          final tag = loved.tags.firstWhere((t) => t != 'gluten-free', orElse: () => loved.category);
          final cands = (await repo.recipes(RecipeQuery(search: tag), limit: 12)).items.where((r) => r.id != loved.id);
          sug = cands.isEmpty ? null : cands.first;
        }
        if (sug != null) because = (loved, sug);
      }
    }
    content.remember([...popular, ...rec, ...trending]);
    if (!mounted) return;
    setState(() {
      _popular = popular;
      _recommended = rec.take(10).toList();
      _trending = trending;
      _city = tr.city;
      _because = because;
    });
  }

  @override
  Widget build(BuildContext context) {
    final content = context.watch<ContentProvider>();
    final s = context.watch<SettingsProvider>();
    final taste = context.watch<TasteProvider>();
    final selected = content.country(s.countryId);
    final countries = taste
        .orderCountries(content.signatureCountries.map((c) => c.id).toList())
        .map(content.country)
        .whereType<Country>()
        .toList();
    final lang = context.lang;

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(slivers: [
          const SliverToBoxAdapter(child: HomeHeader()),
          const SliverToBoxAdapter(child: HeroScoreCard()),
          const SliverToBoxAdapter(child: AskSearchRow()),
          const SliverToBoxAdapter(child: StatsRow()),
          const SliverToBoxAdapter(child: ContinueCooking()),
          const SliverToBoxAdapter(child: _HeadlineFeatures()),
          SliverToBoxAdapter(
            child: SectionHeader(
              context.tr('cook_the_world'),
              subtitle: context.tr('pick_a_country'),
              action: context.tr('all_n_countries', {'n': content.countries.length}),
              onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AllCountriesScreen())),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 176,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: countries.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (ctx, i) => i == countries.length
                    ? _AllCountriesCard(total: content.countries.length)
                    : CountryCard(country: countries[i], selected: countries[i].id == s.countryId),
              ),
            ),
          ),
          if (selected != null && _popular.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SectionHeader(
                context.tr('popular_in_country', {'country': selected.localizedName(lang)}),
                action: context.tr('see_all'),
                onAction: () => openCountry(context, selected),
              ),
            ),
            _carousel(_popular),
          ],
          if (_because != null) ...[
            SliverToBoxAdapter(
              child: SectionHeader(context.tr('because_you_loved', {
                'dish': _because!.$1.localizedTitle(lang),
              })),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: RecipeTile(recipe: _because!.$2),
              ),
            ),
          ],
          if (_recommended.isNotEmpty) ...[
            SliverToBoxAdapter(child: SectionHeader(context.tr('recommended_for_you'), subtitle: _tasteLine(context))),
            _carousel(_recommended),
          ],
          if (_trending.isNotEmpty) ...[
            SliverToBoxAdapter(child: SectionHeader(context.tr('trending_in_city', {'city': _city}))),
            _carousel(_trending),
          ],
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
              child: _PantryPromo(),
            ),
          ),
        ]),
      ),
    );
  }

  String? _tasteLine(BuildContext context) {
    final sum = context.read<TasteProvider>().summary();
    final c = context.read<ContentProvider>().country(sum.topCountry);
    if (c == null) return null;
    if (sum.topTag != null) {
      return context.tr('taste_you_love_tag_country', {'tag': context.tr('tag_${sum.topTag}'), 'adjective': c.adjective});
    }
    return context.tr('taste_you_love_country', {'adjective': c.adjective});
  }

  Widget _carousel(List<Recipe> rs) => SliverToBoxAdapter(
        child: SizedBox(
          height: 236,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: rs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (ctx, i) => RecipeCard(recipe: rs[i], width: 180, imageHeight: 140),
          ),
        ),
      );
}

class CountryCard extends StatelessWidget {
  const CountryCard({super.key, required this.country, this.selected = false});
  final Country country;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = country;
    final t = Theme.of(context);
    return SizedBox(
      width: 150,
      child: Container(
        decoration: BoxDecoration(
          color: t.colorScheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(Ds.rCard),
          boxShadow: Ds.shadow(context),
          border: Border.all(color: selected ? Ds.blue : Colors.transparent, width: 2),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(Ds.rCard),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openCountry(context, c),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                height: 70,
                width: double.infinity,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [
                    Color.lerp(c.primaryColor, Colors.white, 0.84)!,
                    Color.lerp(c.accentColor, Colors.white, 0.9)!,
                  ]),
                ),
                padding: const EdgeInsets.all(12),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.flagEmoji, style: const TextStyle(fontSize: 30)),
                  const Spacer(),
                  Text(c.heroEmoji, style: const TextStyle(fontSize: 22)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.localizedName(context.lang), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(c.greeting, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall?.copyWith(color: Ds.grey)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Fridge To Feast · Eat On A Budget · Rescue My Dish.
class _HeadlineFeatures extends StatelessWidget {
  const _HeadlineFeatures();

  @override
  Widget build(BuildContext context) {
    Future<void> go(Widget screen, {String? loginReason}) async {
      if (loginReason != null && !await requireLogin(context, loginReason)) return;
      if (context.mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      child: Column(children: [
        _FeatureCard(
          pose: IfeePose.fridge,
          title: context.tr('fridge_to_feast'),
          body: context.tr('fridge_card_sub'),
          onTap: () => go(const FridgeScreen(), loginReason: 'login_reason_fridge'),
          big: true,
        ),
        const SizedBox(height: 12),
        _FeatureCard(
          pose: IfeePose.allergies,
          title: context.tr('check_my_allergies'),
          body: context.tr('allergy_card_sub'),
          onTap: () => openAllergyCheck(context),
          big: true,
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: _FeatureCard(
              pose: IfeePose.bowl,
              title: context.tr('eat_on_a_budget'),
              body: context.tr('budget_card_sub'),
              onTap: () => go(const BudgetScreen(), loginReason: 'login_reason_budget'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _FeatureCard(
              pose: IfeePose.rescue,
              title: context.tr('rescue_my_dish'),
              body: context.tr('rescue_card_sub'),
              onTap: () => go(const RescueScreen()),
            ),
          ),
        ]),
      ]),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({required this.pose, required this.title, required this.body, required this.onTap, this.big = false});
  final IfeePose pose;
  final String title, body;
  final VoidCallback onTap;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SoftCard(
      onTap: onTap,
      padding: EdgeInsets.all(big ? 16 : 14),
      child: big
          ? Row(children: [
              IfeeIcon(pose: pose, dimension: 84),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: t.textTheme.titleLarge),
                  const SizedBox(height: 2),
                  Text(body, style: t.textTheme.bodyMedium?.copyWith(color: Ds.grey)),
                ]),
              ),
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(gradient: Ds.blueGradient, shape: BoxShape.circle),
                child: const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 20),
              ),
            ])
          : SizedBox(
              height: 150,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                IfeeIcon(pose: pose, dimension: 64),
                const Spacer(),
                Text(title, style: t.textTheme.titleSmall),
                Text(body, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall?.copyWith(color: Ds.grey)),
              ]),
            ),
    );
  }
}

class _AllCountriesCard extends StatelessWidget {
  const _AllCountriesCard({required this.total});
  final int total;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SizedBox(
      width: 150,
      child: Card(
        child: InkWell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AllCountriesScreen())),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('🌍', style: TextStyle(fontSize: 32)),
              const Spacer(),
              Text(context.tr('all_n_countries', {'n': total}), style: t.textTheme.titleSmall),
              Text(context.tr('search_any_country'), style: t.textTheme.bodySmall),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PantryPromo extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final loc = context.watch<SettingsProvider>().location;
    final saved = context.watch<LibraryProvider>().myPantry.length;
    return SoftCard(
      color: t.brightness == Brightness.dark ? null : const Color(0xFFEAF2FD),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PantrySearchScreen())),
      padding: const EdgeInsets.all(18),
      child: Row(children: [
        const Text('🧺', style: TextStyle(fontSize: 40)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.tr('pantry_engine'), style: t.textTheme.titleMedium),
            const SizedBox(height: 2),
            Text(context.tr('pantry_engine_promo_$loc'), style: t.textTheme.bodyMedium?.copyWith(color: Ds.grey)),
            if (saved > 0) Text(context.tr('my_pantry_count', {'n': saved}), style: t.textTheme.bodySmall),
          ]),
        ),
        const Icon(Icons.chevron_right_rounded, color: Ds.blue),
      ]),
    );
  }
}
