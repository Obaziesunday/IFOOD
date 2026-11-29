import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../models/country.dart';
import '../models/filters.dart';
import '../models/recipe.dart';
import '../services/analytics_service.dart';
import '../state/content_provider.dart';
import '../state/recipe_pager.dart';
import '../state/settings_provider.dart';
import '../widgets/recipe_card.dart';
import '../widgets/search_fallback.dart';
import '../widgets/sheets.dart';

/// Signature carousel + search any dish + filters + infinite "Explore all".
class CountryDetailScreen extends StatefulWidget {
  const CountryDetailScreen({super.key, required this.countryId, this.initialSearch});
  final String countryId;
  final String? initialSearch;

  @override
  State<CountryDetailScreen> createState() => _CountryDetailScreenState();
}

class _CountryDetailScreenState extends State<CountryDetailScreen> {
  late RecipePager _signature;
  late RecipePager _explore;
  final _scroll = ScrollController();
  final _sigScroll = ScrollController();
  late final TextEditingController _search = TextEditingController(text: widget.initialSearch ?? '');
  RecipeFilter _filter = RecipeFilter.all;
  Timer? _debounce;
  String _loggedQuery = '';

  @override
  void initState() {
    super.initState();
    final content = context.read<ContentProvider>();
    _signature = RecipePager(content.repo, RecipeQuery(countryId: widget.countryId, filter: RecipeFilter.signature),
        pageSize: 10, onLoaded: content.remember)
      ..loadMore();
    _explore = RecipePager(content.repo, _query(), onLoaded: content.remember)
      ..addListener(_logSearch)
      ..loadMore();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) _explore.loadMore();
    });
    _sigScroll.addListener(() {
      if (_sigScroll.position.pixels > _sigScroll.position.maxScrollExtent - 300) _signature.loadMore();
    });
  }

  RecipeQuery _query() => RecipeQuery(
        countryId: widget.countryId,
        filter: _filter,
        kind: _filter == RecipeFilter.drinks ? RecipeKind.drink : RecipeKind.food,
        search: _search.text,
      );

  void _logSearch() {
    final q = _search.text.trim();
    if (q.isEmpty || !_explore.loadedOnce || _explore.loading || q == _loggedQuery) return;
    _loggedQuery = q;
    context.read<AnalyticsService>().dishSearched(q, widget.countryId, _explore.items.length);
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      if (mounted) setState(() => _explore.setQuery(_query()));
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _signature.dispose();
    _explore.dispose();
    _scroll.dispose();
    _sigScroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _switchCountry(Country c, String q) {
    context.read<SettingsProvider>().selectCountry(c.id);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => CountryDetailScreen(countryId: c.id, initialSearch: q)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = context.watch<ContentProvider>();
    final country = content.country(widget.countryId);
    if (country == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final t = Theme.of(context);
    final lang = context.lang;
    final onHero = country.primaryColor.computeLuminance() > 0.5 ? kInk : Colors.white;
    final searching = _search.text.trim().isNotEmpty;

    return Scaffold(
      body: CustomScrollView(controller: _scroll, slivers: [
        SliverAppBar(
          pinned: true,
          expandedHeight: 210,
          backgroundColor: country.primaryColor,
          foregroundColor: onHero,
          title: Text(country.localizedName(lang), style: TextStyle(color: onHero)),
          flexibleSpace: FlexibleSpaceBar(
            collapseMode: CollapseMode.pin,
            background: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [country.primaryColor, Color.lerp(country.primaryColor, country.accentColor, 0.5)!],
                ),
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 56, 20, 16),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
                        Text(country.greeting,
                            style: t.textTheme.headlineMedium?.copyWith(color: onHero)),
                        Text(country.greetingMeaning, style: TextStyle(color: onHero.withValues(alpha: 0.85))),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: onHero.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            context.tr('measured_in_${country.measurementDefault.name}'),
                            style: TextStyle(color: onHero, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ]),
                    ),
                    Text(country.flagEmoji, style: const TextStyle(fontSize: 64)),
                  ]),
                ),
              ),
            ),
          ),
        ),
        // A. Signature dishes — horizontal, paginated, no fixed length.
        SliverToBoxAdapter(
          child: SectionHeader(context.tr('signature_dishes_from', {'country': country.localizedName(lang)})),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 236,
            child: ListenableBuilder(
              listenable: _signature,
              builder: (ctx, _) => ListView.separated(
                controller: _sigScroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: _signature.items.length + (_signature.hasMore ? 1 : 0),
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (ctx, i) => i >= _signature.items.length
                    ? const SizedBox(width: 60, child: Center(child: CircularProgressIndicator()))
                    : RecipeCard(recipe: _signature.items[i], width: 180, imageHeight: 140),
              ),
            ),
          ),
        ),
        // B. Explore all / search any dish.
        SliverToBoxAdapter(child: SectionHeader(context.tr('explore_all'))),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              controller: _search,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: context.tr('search_any_dish_in', {'adjective': country.adjective}),
                suffixIcon: searching
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _search.clear();
                          _onSearchChanged('');
                        },
                      )
                    : null,
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
              children: [
                for (final f in RecipeFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(context.tr(f.l10nKey)),
                      selected: _filter == f,
                      onSelected: (_) => setState(() {
                        _filter = f;
                        _explore.setQuery(_query());
                      }),
                    ),
                  ),
              ],
            ),
          ),
        ),
        ListenableBuilder(
          listenable: _explore,
          builder: (ctx, _) {
            if (_explore.loadedOnce && _explore.items.isEmpty && !_explore.loading) {
              return SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                sliver: SliverToBoxAdapter(
                  child: searching
                      ? SearchFallback(
                          query: _search.text,
                          country: country,
                          kind: _filter == RecipeFilter.drinks ? RecipeKind.drink : RecipeKind.food,
                          onSwitchCountry: _switchCountry,
                        )
                      : _NoFilterMatch(onReset: () => setState(() {
                            _filter = RecipeFilter.all;
                            _explore.setQuery(_query());
                          })),
                ),
              );
            }
            return SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
              sliver: SliverList.builder(
                itemCount: _explore.items.length + 1,
                itemBuilder: (ctx, i) {
                  if (i == _explore.items.length) {
                    if (!_explore.hasMore && searching) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextButton.icon(
                          icon: const Icon(Icons.add_circle_outline_rounded),
                          label: Text(context.tr('cant_find_request', {'dish': _search.text.trim()})),
                          onPressed: () => showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            builder: (_) => SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                              child: SearchFallback(
                                query: _search.text,
                                country: country,
                                kind: _filter == RecipeFilter.drinks ? RecipeKind.drink : RecipeKind.food,
                                onSwitchCountry: (c, q) {
                                  Navigator.pop(context);
                                  _switchCountry(c, q);
                                },
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                    return LoadMoreIndicator(pager: _explore);
                  }
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: RecipeTile(recipe: _explore.items[i]),
                  );
                },
              ),
            );
          },
        ),
      ]),
    );
  }
}

class _NoFilterMatch extends StatelessWidget {
  const _NoFilterMatch({required this.onReset});
  final VoidCallback onReset;
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            const Text('🍽️', style: TextStyle(fontSize: 36)),
            const SizedBox(height: 8),
            Text(context.tr('filter_no_match'), textAlign: TextAlign.center),
            TextButton(onPressed: onReset, child: Text(context.tr('show_all_dishes'))),
          ]),
        ),
      );
}
