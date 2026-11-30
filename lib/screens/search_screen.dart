import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../core/text_utils.dart';
import '../models/country.dart';
import '../models/filters.dart';
import '../models/recipe.dart';
import '../services/analytics_service.dart';
import '../state/content_provider.dart';
import '../state/recipe_pager.dart';
import '../widgets/recipe_card.dart';
import '../widgets/search_fallback.dart';
import '../widgets/sheets.dart';
import 'home_screen.dart';
import 'pantry_search_screen.dart';

/// Global search: by dish, ingredient or country. Unlimited, paginated results.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.initialQuery = ''});
  final String initialQuery;
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final _ctrl = TextEditingController(text: widget.initialQuery);
  final _scroll = ScrollController();
  late final RecipePager _food;
  late final RecipePager _drinks;
  Timer? _debounce;
  String _scope = 'all'; // all / dishes / drinks / countries

  @override
  void initState() {
    super.initState();
    final content = context.read<ContentProvider>();
    _food = RecipePager(content.repo, RecipeQuery(search: _ctrl.text), onLoaded: content.remember);
    _drinks = RecipePager(content.repo, RecipeQuery(search: _ctrl.text, kind: RecipeKind.drink), pageSize: 6,
        onLoaded: content.remember);
    if (_ctrl.text.isNotEmpty) _run();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 500) _food.loadMore();
    });
  }

  void _run() {
    final q = _ctrl.text;
    _food.setQuery(RecipeQuery(search: q));
    _drinks.setQuery(RecipeQuery(search: q, kind: RecipeKind.drink));
    if (q.trim().isNotEmpty) {
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted && _ctrl.text == q && _food.loadedOnce) {
          context.read<AnalyticsService>().dishSearched(q, null, _food.items.length);
        }
      });
    }
    setState(() {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    _scroll.dispose();
    _food.dispose();
    _drinks.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final content = context.watch<ContentProvider>();
    final q = _ctrl.text.trim();
    final countries = q.isEmpty
        ? <Country>[]
        : content.countries
            .where((c) => matchScore(q, [c.name, c.adjective, ...c.nameTranslations.values]) > 0)
            .toList();
    final showCountries = _scope == 'all' || _scope == 'countries';
    final showDrinks = _scope == 'all' || _scope == 'drinks';
    final showDishes = _scope == 'all' || _scope == 'dishes';
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('search_label')), titleTextStyle: t.textTheme.headlineSmall),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(Ds.rPill), boxShadow: Ds.shadow(context)),
            child: TextField(
              controller: _ctrl,
              autofocus: widget.initialQuery.isEmpty,
              textInputAction: TextInputAction.search,
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 280), _run);
              },
              onSubmitted: (_) => _run(),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: context.tr('search_dish_ingredient_country'),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Ds.rPill), borderSide: BorderSide.none),
              ),
            ),
          ),
        ),
        SizedBox(
          height: 46,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
            for (final (k, label) in [
              ('all', context.tr('filter_all')),
              ('dishes', context.tr('dishes')),
              ('drinks', context.tr('drinks_title')),
              ('countries', context.tr('countries')),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(label: Text(label), selected: _scope == k, onSelected: (_) => setState(() => _scope = k)),
              ),
          ]),
        ),
        Expanded(child: q.isEmpty
          ? ListView(padding: const EdgeInsets.all(20), children: [
              Text(context.tr('try_searching'), style: t.textTheme.titleMedium),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final s in const ['Jollof', 'Plantain', 'Tacos', 'Curry', 'Scotch bonnet', 'Ramen', 'Japan', 'Tagine'])
                  ActionChip(
                    label: Text(s),
                    onPressed: () {
                      _ctrl.text = s;
                      _run();
                    },
                  ),
              ]),
              const SizedBox(height: 20),
              ListTile(
                leading: const Text('🧺', style: TextStyle(fontSize: 26)),
                title: Text(context.tr('pantry_engine')),
                subtitle: Text(context.tr('pantry_engine_hint')),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PantrySearchScreen())),
              ),
            ])
          : ListenableBuilder(
              listenable: Listenable.merge([_food, _drinks]),
              builder: (ctx, _) {
                final none = _food.loadedOnce && _drinks.loadedOnce && _food.items.isEmpty && _drinks.items.isEmpty;
                return ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 8, 16, 30), children: [
                  for (final c in showCountries ? countries : const <Country>[])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        color: c.primaryColor.withValues(alpha: 0.12),
                        child: ListTile(
                          leading: Text(c.flagEmoji, style: const TextStyle(fontSize: 30)),
                          title: Text(c.localizedName(context.lang)),
                          subtitle: Text(context.tr('explore_country_dishes', {'adjective': c.adjective})),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => openCountry(context, c),
                        ),
                      ),
                    ),
                  if (none && countries.isEmpty)
                    SearchFallback(query: q, country: null, kind: RecipeKind.food),
                  if (showDrinks && _drinks.items.isNotEmpty) ...[
                    Text(context.tr('drinks_title'), style: t.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    for (final r in _drinks.items)
                      Padding(padding: const EdgeInsets.only(bottom: 10), child: RecipeTile(recipe: r)),
                    if (_drinks.hasMore)
                      TextButton(onPressed: _drinks.loadMore, child: Text(context.tr('more_drinks'))),
                  ],
                  if (showDishes && _food.items.isNotEmpty) ...[
                    Text(context.tr('dishes'), style: t.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    for (final r in _food.items)
                      Padding(padding: const EdgeInsets.only(bottom: 10), child: RecipeTile(recipe: r)),
                  ],
                  if (showDishes) LoadMoreIndicator(pager: _food),
                ]);
              },
            )),
      ]),
    );
  }
}
