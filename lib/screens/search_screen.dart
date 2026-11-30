import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../core/text_utils.dart';
import '../data/local_content_repository.dart';
import '../models/country.dart';
import '../models/recipe.dart';
import '../services/allergy_checker.dart';
import '../services/analytics_service.dart';
import '../services/dish_facts.dart';
import '../state/allergy_provider.dart';
import '../state/content_provider.dart';
import '../state/settings_provider.dart';
import '../widgets/ifee_icon.dart';
import '../widgets/recipe_card.dart';
import '../widgets/search_fallback.dart';
import 'all_countries_screen.dart';
import 'country_detail_screen.dart' show DishFilter;
import 'home_screen.dart';
import 'pantry_search_screen.dart';

/// Global search over EVERY dish and drink of all 195 countries, plus countries.
/// Filters: country · category · allergy-safe · budget · veggie (· quick).
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.initialQuery = ''});
  final String initialQuery;
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final _ctrl = TextEditingController(text: widget.initialQuery);
  Timer? _debounce;
  List<Recipe>? _all;
  Country? _country;
  DishTab? _tab;
  final _filters = <DishFilter>{};

  @override
  void initState() {
    super.initState();
    context.read<ContentProvider>().everything().then((all) {
      if (mounted) setState(() => _all = all);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  bool get _filtering => _country != null || _tab != null || _filters.isNotEmpty;

  List<Recipe> _results(String q, String location) {
    final allergies = context.read<AllergyProvider>().profile;
    Iterable<Recipe> pool = _all ?? const [];
    if (_country != null) pool = pool.where((r) => r.countryId == _country!.id);
    if (_tab != null) pool = pool.where((r) => DishTab.of(r) == _tab);
    for (final f in _filters) {
      pool = pool.where((r) => switch (f) {
            DishFilter.veggie => r.isVegetarian,
            DishFilter.budget => isBudget(r, location),
            DishFilter.allergySafe => allergies.isEmpty || AllergyChecker.recipeHits(r, allergies).definite.isEmpty,
            DishFilter.quick => r.isQuick,
          });
    }
    if (q.isEmpty) return pool.toList();
    final scored = pool.map((r) => (r, LocalContentRepository.score(r, q))).where((e) => e.$2 > 0).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    return scored.map((e) => e.$1).toList();
  }

  void _logged(String q, int n) {
    if (q.isEmpty) return;
    context.read<AnalyticsService>().dishSearched(q, _country?.id, n);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final content = context.watch<ContentProvider>();
    final location = context.watch<SettingsProvider>().location;
    context.watch<AllergyProvider>();
    final q = _ctrl.text.trim();
    final countries = q.isEmpty || _filtering
        ? <Country>[]
        : content.countries.where((c) => matchScore(q, [c.name, c.adjective, ...c.nameTranslations.values]) > 0).toList();
    final showResults = q.isNotEmpty || _filtering;
    final results = showResults ? _results(q, location) : const <Recipe>[];

    Widget chip(String label, bool on, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilterChip(label: Text(label), selected: on, onSelected: (_) => onTap()),
        );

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
                _debounce = Timer(const Duration(milliseconds: 250), () {
                  if (!mounted) return;
                  setState(() {});
                  _logged(_ctrl.text.trim(), _results(_ctrl.text.trim(), location).length);
                });
              },
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: context.tr('search_everything_hint'),
                suffixIcon: q.isEmpty ? null : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(_ctrl.clear)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Ds.rPill), borderSide: BorderSide.none),
              ),
            ),
          ),
        ),
        // Country + filters
        SizedBox(
          height: 46,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: InputChip(
                avatar: Text(_country?.flagEmoji ?? '🌍'),
                label: Text(_country?.localizedName(context.lang) ?? context.tr('any_country')),
                selected: _country != null,
                onPressed: () async {
                  final c = await pickCountry(context);
                  if (c != null && mounted) setState(() => _country = c);
                },
                onDeleted: _country == null ? null : () => setState(() => _country = null),
              ),
            ),
            for (final f in DishFilter.values)
              chip(context.tr('dish_filter_${f.name}'), _filters.contains(f),
                  () => setState(() => _filters.contains(f) ? _filters.remove(f) : _filters.add(f))),
          ]),
        ),
        SizedBox(
          height: 46,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
            for (final d in DishTab.values) chip(context.tr(d.l10nKey), _tab == d, () => setState(() => _tab = _tab == d ? null : d)),
          ]),
        ),
        Expanded(
          child: !showResults
              ? ListView(padding: const EdgeInsets.all(20), children: [
                  Text(context.tr('try_searching'), style: t.textTheme.titleMedium),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final s in const ['Jollof', 'Plantain', 'Tacos', 'Curry', 'Egusi', 'Ramen', 'Brazil', 'Peanut'])
                      ActionChip(label: Text(s), onPressed: () => setState(() => _ctrl.text = s)),
                  ]),
                  const SizedBox(height: 20),
                  ListTile(
                    leading: const Text('🧺', style: TextStyle(fontSize: 26)),
                    title: Text(context.tr('pantry_engine')),
                    subtitle: Text(context.tr('pantry_engine_hint')),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PantrySearchScreen())),
                  ),
                ])
              : _all == null
                  ? const Center(child: IfeeLoading())
                  : CustomScrollView(slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        sliver: SliverList.list(children: [
                          for (final c in countries)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: CountryRow(country: c),
                            ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(context.tr('n_results', {'n': results.length}), style: t.textTheme.titleSmall),
                          ),
                          if (results.isEmpty && countries.isEmpty)
                            q.isEmpty
                                ? Text(context.tr('filter_no_match'))
                                : SearchFallback(query: q, country: _country, kind: RecipeKind.food),
                        ]),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
                        sliver: SliverList.builder(
                          itemCount: results.length,
                          itemBuilder: (_, i) => Padding(padding: const EdgeInsets.only(bottom: 10), child: RecipeTile(recipe: results[i])),
                        ),
                      ),
                    ]),
        ),
      ]),
    );
  }
}
