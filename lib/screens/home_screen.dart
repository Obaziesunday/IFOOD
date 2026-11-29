import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../models/country.dart';
import '../models/filters.dart';
import '../models/recipe.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/settings_provider.dart';
import '../state/taste_provider.dart';
import '../widgets/recipe_card.dart';
import '../widgets/sheets.dart';
import 'country_detail_screen.dart';
import 'pantry_search_screen.dart';
import 'search_screen.dart';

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
    for (final cid in ordered.take(3)) {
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
    final t = Theme.of(context);
    final content = context.watch<ContentProvider>();
    final s = context.watch<SettingsProvider>();
    final taste = context.watch<TasteProvider>();
    final selected = content.country(s.countryId);
    final countries = taste
        .orderCountries(content.countries.map((c) => c.id).toList())
        .map(content.country)
        .whereType<Country>()
        .toList();
    final lang = context.lang;

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      selected != null ? '${selected.flagEmoji}  ${selected.greeting}' : context.tr('home_hello'),
                      style: t.textTheme.headlineSmall,
                    ),
                    Text(
                      selected != null ? selected.greetingMeaning : context.tr('tagline'),
                      style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                  ]),
                ),
                IconButton(
                  tooltip: context.tr('language'),
                  icon: const Icon(Icons.language_rounded),
                  onPressed: () => showLanguageSheet(context),
                ),
              ]),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen())),
                child: IgnorePointer(
                  child: TextField(
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: context.tr('search_dish_ingredient_country'),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(child: SectionHeader(context.tr('cook_the_world'), subtitle: context.tr('pick_a_country'))),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 176,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: countries.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (ctx, i) => CountryCard(country: countries[i], selected: countries[i].id == s.countryId),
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
    final onColor = c.primaryColor.computeLuminance() > 0.5 ? kInk : Colors.white;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      width: 150,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(kRadius),
        boxShadow: softShadow(context),
        border: selected ? Border.all(color: c.accentColor, width: 3) : null,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.primaryColor, Color.lerp(c.primaryColor, c.accentColor, 0.45)!],
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(kRadius),
          onTap: () => openCountry(context, c),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(c.flagEmoji, style: const TextStyle(fontSize: 30)),
                const Spacer(),
                Text(c.heroEmoji, style: const TextStyle(fontSize: 26)),
              ]),
              const Spacer(),
              Text(c.localizedName(context.lang),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w600, fontSize: 16, color: onColor)),
              Text(c.greeting,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: onColor.withValues(alpha: 0.85), fontSize: 12)),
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
    return Card(
      color: t.colorScheme.secondary.withValues(alpha: 0.16),
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PantrySearchScreen())),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(children: [
            const Text('🧺', style: TextStyle(fontSize: 40)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.tr('pantry_engine'), style: t.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(context.tr('pantry_engine_promo_$loc'), style: t.textTheme.bodyMedium),
                if (saved > 0)
                  Text(context.tr('my_pantry_count', {'n': saved}), style: t.textTheme.bodySmall),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded),
          ]),
        ),
      ),
    );
  }
}
