import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../models/filters.dart';
import '../models/recipe.dart';
import '../state/content_provider.dart';
import '../state/recipe_pager.dart';
import '../state/settings_provider.dart';
import '../widgets/recipe_card.dart';
import '../widgets/search_fallback.dart';
import '../widgets/sheets.dart';
import 'all_countries_screen.dart';
import 'country_detail_screen.dart' show ComingSoonCard;

const _drinkFilters = [
  RecipeFilter.all,
  RecipeFilter.signature,
  RecipeFilter.withVideo,
  RecipeFilter.quick,
  RecipeFilter.sweet,
];

/// Drinks by country — unlimited, paginated, searchable, with requests for missing drinks.
class DrinksScreen extends StatefulWidget {
  const DrinksScreen({super.key});
  @override
  State<DrinksScreen> createState() => _DrinksScreenState();
}

class _DrinksScreenState extends State<DrinksScreen> {
  String? _country;
  RecipeFilter _filter = RecipeFilter.all;
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late final RecipePager _pager;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    final content = context.read<ContentProvider>();
    _country = context.read<SettingsProvider>().countryId;
    _pager = RecipePager(content.repo, _query(), onLoaded: content.remember)..loadMore();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 500) _pager.loadMore();
    });
  }

  RecipeQuery _query() =>
      RecipeQuery(countryId: _country, kind: RecipeKind.drink, filter: _filter, search: _search.text);

  void _update() => setState(() => _pager.setQuery(_query()));

  @override
  void dispose() {
    _debounce?.cancel();
    _pager.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final content = context.watch<ContentProvider>();
    final country = content.country(_country);
    return SafeArea(
      bottom: false,
      child: CustomScrollView(controller: _scroll, slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('drinks_title'), style: t.textTheme.headlineSmall),
              Text(context.tr('drinks_sub'), style: t.textTheme.bodyMedium),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text('🌍 ${context.tr('all_countries')}'),
                    selected: _country == null,
                    onSelected: (_) {
                      _country = null;
                      _update();
                    },
                  ),
                ),
                if (country != null && !country.signature)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text('${country.flagEmoji} ${country.localizedName(context.lang)}'),
                      selected: true,
                      onSelected: (_) {},
                    ),
                  ),
                for (final c in content.signatureCountries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text('${c.flagEmoji} ${c.localizedName(context.lang)}'),
                      selected: _country == c.id,
                      onSelected: (_) {
                        _country = c.id;
                        _update();
                      },
                    ),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.public_rounded, size: 18),
                  label: Text(context.tr('more_countries')),
                  onPressed: () async {
                    final c = await pickCountry(context);
                    if (c != null) {
                      _country = c.id;
                      _update();
                    }
                  },
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: TextField(
              controller: _search,
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 280), _update);
              },
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: country == null
                    ? context.tr('search_any_drink')
                    : context.tr('search_any_drink_in', {'adjective': country.adjective}),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 54,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
              children: [
                for (final f in _drinkFilters)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(context.tr(f.l10nKey)),
                      selected: _filter == f,
                      onSelected: (_) {
                        _filter = f;
                        _update();
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
        ListenableBuilder(
          listenable: _pager,
          builder: (ctx, _) {
            if (country != null && !country.signature) {
              return SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
                sliver: SliverToBoxAdapter(child: ComingSoonCard(country: country)),
              );
            }
            if (_pager.loadedOnce && !_pager.loading && _pager.items.isEmpty) {
              return SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
                sliver: SliverToBoxAdapter(
                  child: _search.text.trim().isEmpty
                      ? Center(
                          child: TextButton(
                            onPressed: () {
                              _filter = RecipeFilter.all;
                              _update();
                            },
                            child: Text(context.tr('show_all_drinks')),
                          ),
                        )
                      : SearchFallback(
                          query: _search.text,
                          country: country,
                          kind: RecipeKind.drink,
                          onSwitchCountry: (c, q) {
                            _country = c.id;
                            _update();
                          },
                        ),
                ),
              );
            }
            return SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              sliver: SliverList.builder(
                itemCount: _pager.items.length + 1,
                itemBuilder: (ctx, i) => i == _pager.items.length
                    ? LoadMoreIndicator(pager: _pager)
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: RecipeTile(
                          recipe: _pager.items[i],
                          trailing: Text(_pager.items[i].isHot ? '☕' : '🧊', style: const TextStyle(fontSize: 18)),
                        ),
                      ),
              ),
            );
          },
        ),
      ]),
    );
  }
}
