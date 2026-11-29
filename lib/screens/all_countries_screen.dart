import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../models/country.dart';
import '../state/content_provider.dart';
import 'home_screen.dart';

const kRegions = ['Africa', 'Europe', 'Asia', 'Middle East', 'Americas', 'Caribbean', 'Oceania'];

/// Pick any country (returns it) — used by Drinks / Planner filters.
Future<Country?> pickCountry(BuildContext context) => Navigator.of(context)
    .push<Country>(MaterialPageRoute(builder: (_) => const AllCountriesScreen(pickMode: true)));

/// Every country in the world: searchable, filterable by region, paginated.
class AllCountriesScreen extends StatefulWidget {
  const AllCountriesScreen({super.key, this.pickMode = false});
  final bool pickMode;
  @override
  State<AllCountriesScreen> createState() => _AllCountriesScreenState();
}

class _AllCountriesScreenState extends State<AllCountriesScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final List<Country> _items = [];
  Object? _cursor;
  bool _hasMore = true;
  bool _loading = false;
  String? _region;
  int _gen = 0;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _reset();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 500) _more();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _reset() {
    _gen++;
    setState(() {
      _items.clear();
      _cursor = null;
      _hasMore = true;
      _loading = false;
    });
    _more();
  }

  Future<void> _more() async {
    if (_loading || !_hasMore) return;
    final gen = _gen;
    setState(() => _loading = true);
    final p = await context.read<ContentProvider>().repo.countriesPage(search: _search.text, region: _region, cursor: _cursor, limit: 30);
    if (!mounted || gen != _gen) return;
    setState(() {
      _items.addAll(p.items);
      _cursor = p.cursor;
      _hasMore = p.hasMore;
      _loading = false;
    });
  }

  void _open(Country c) {
    if (widget.pickMode) {
      Navigator.pop(context, c);
    } else {
      openCountry(context, c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final total = context.read<ContentProvider>().countries.length;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(widget.pickMode ? 'pick_a_country_title' : 'all_countries_title', {'n': total}))),
      body: CustomScrollView(controller: _scroll, slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _search,
              autofocus: widget.pickMode,
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 250), _reset);
              },
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: context.tr('search_countries')),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 48,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(context.tr('all_regions')),
                  selected: _region == null,
                  onSelected: (_) {
                    _region = null;
                    _reset();
                  },
                ),
              ),
              for (final r in kRegions)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(context.tr('region_${r.toLowerCase().replaceAll(' ', '_')}')),
                    selected: _region == r,
                    onSelected: (_) {
                      _region = r;
                      _reset();
                    },
                  ),
                ),
            ]),
          ),
        ),
        if (!_loading && _items.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(context.tr('no_country_match', {'q': _search.text}), textAlign: TextAlign.center),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          sliver: SliverList.builder(
            itemCount: _items.length + (_hasMore ? 1 : 0),
            itemBuilder: (ctx, i) {
              if (i >= _items.length) {
                return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
              }
              final c = _items[i];
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: LinearGradient(colors: [c.primaryColor, Color.lerp(c.primaryColor, c.accentColor, 0.5)!]),
                    ),
                    alignment: Alignment.center,
                    child: Text(c.flagEmoji, style: const TextStyle(fontSize: 24)),
                  ),
                  title: Text(c.localizedName(context.lang), style: t.textTheme.titleSmall),
                  subtitle: Text('${c.greeting} · ${c.greetingMeaning}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: c.signature
                      ? Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: kBrandSecondary.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(8)),
                          child: Text('⭐ ${context.tr('badge_signature')}', style: t.textTheme.labelSmall),
                        )
                      : Text('⏳ ${context.tr('badge_coming_soon')}', style: t.textTheme.labelSmall),
                  onTap: () => _open(c),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}
