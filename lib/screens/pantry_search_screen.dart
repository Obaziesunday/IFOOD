import 'store_screens.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/units.dart';
import '../models/page.dart';
import '../models/pantry.dart';
import '../services/pantry_query.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/settings_provider.dart';
import 'recipe_detail_screen.dart' show kSwapLocations;

/// Diaspora Pantry Engine search: "Where do I find Scotch Bonnet in London?"
class PantrySearchScreen extends StatefulWidget {
  const PantrySearchScreen({super.key, this.initialQuery = ''});
  final String initialQuery;
  @override
  State<PantrySearchScreen> createState() => _PantrySearchScreenState();
}

class _PantrySearchScreenState extends State<PantrySearchScreen> {
  late final _ctrl = TextEditingController(text: widget.initialQuery);
  final _scroll = ScrollController();
  final List<PantryItem> _items = [];
  Object? _cursor;
  bool _hasMore = true;
  bool _loading = false;
  int _gen = 0;
  String? _loc;
  String? _place;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _run();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) _more();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _run() {
    final parsed = PantryQuery.parse(_ctrl.text);
    _gen++;
    setState(() {
      _items.clear();
      _cursor = null;
      _hasMore = true;
      _loading = false;
      if (parsed.location != null) {
        _loc = parsed.location;
        _place = parsed.place;
      }
    });
    _more();
  }

  Future<void> _more() async {
    if (_loading || !_hasMore) return;
    final gen = _gen;
    setState(() => _loading = true);
    final q = PantryQuery.parse(_ctrl.text).ingredient;
    final PageResult<PantryItem> page =
        await context.read<ContentProvider>().repo.searchPantry(q, cursor: _cursor, limit: 20);
    if (!mounted || gen != _gen) return;
    setState(() {
      _items.addAll(page.items);
      _cursor = page.cursor;
      _hasMore = page.hasMore;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final settings = context.watch<SettingsProvider>();
    final loc = _loc ?? settings.swapLocation;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('pantry_engine'))),
      body: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 4, 16, 30), children: [
        Text(context.tr('pantry_engine_sub'), style: t.textTheme.bodyMedium),
        const SizedBox(height: 12),
        TextField(
          controller: _ctrl,
          textInputAction: TextInputAction.search,
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 300), _run);
          },
          onSubmitted: (_) => _run(),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: context.tr('pantry_search_hint'),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => StoreSearchScreen(initialQuery: _ctrl.text.trim().isEmpty ? 'Scotch bonnet' : _ctrl.text.trim()),
            )),
            icon: const Icon(Icons.storefront_rounded),
            label: Text(context.tr('st_find_shops')),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final ex in const [
            'Where do I find Scotch Bonnet in London?',
            'Ugu leaf in Houston',
            'Kasuri methi substitute',
            'Preserved lemons in Lagos',
          ])
            ActionChip(
              label: Text(ex),
              onPressed: () {
                _ctrl.text = ex;
                _run();
              },
            ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Text(context.tr('show_swaps_for'), style: t.textTheme.titleSmall),
          const SizedBox(width: 8),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final (code, flag) in kSwapLocations)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('$flag ${context.tr('loc_short_$code')}'),
                      selected: loc == code,
                      onSelected: (_) => setState(() {
                        _loc = code;
                        _place = null;
                      }),
                    ),
                  ),
              ]),
            ),
          ),
        ]),
        if (_place != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(context.tr('results_for_place', {'place': _place}), style: t.textTheme.bodySmall),
          ),
        const SizedBox(height: 10),
        if (!_loading && _items.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Text(context.tr('pantry_no_match', {'q': PantryQuery.parse(_ctrl.text).ingredient})),
            ),
          ),
        for (final p in _items) _PantryCard(item: p, location: loc),
        if (_loading) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
      ]),
    );
  }
}

class _PantryCard extends StatelessWidget {
  const _PantryCard({required this.item, required this.location});
  final PantryItem item;
  final String location;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final lib = context.watch<LibraryProvider>();
    final country = context.read<ContentProvider>().country(item.originCountry);
    final swap = item.swapFor(location);
    final have = lib.myPantry.contains(item.id);
    final where = item.whereToFindOriginal[location];
    final name = item.localizedName(context.lang);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(country?.flagEmoji ?? '🌍', style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(name == item.name ? name : '$name (${item.name})', style: t.textTheme.titleMedium),
              ),
              IconButton(
                tooltip: context.tr(have ? 'in_my_pantry' : 'add_to_my_pantry'),
                icon: Icon(have ? Icons.inventory_2_rounded : Icons.inventory_2_outlined,
                    color: have ? t.colorScheme.primary : null),
                onPressed: () => lib.togglePantry(item.id),
              ),
            ]),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => StoreSearchScreen(initialIngredient: item.name))),
                icon: const Icon(Icons.storefront_rounded, size: 18),
                label: Text(context.tr('st_where_near_you')),
              ),
            ),
            if (item.aliases.isNotEmpty)
              Text(item.aliases.join(' · '), style: t.textTheme.bodySmall),
            const SizedBox(height: 8),
            if (swap == null)
              Text(context.tr('no_swap_for_location'), style: t.textTheme.bodyMedium)
            else if (swap.isOriginal)
              Text('✅ ${context.tr('original_at', {'shop': swap.shop, 'aisle': swap.aisle})}',
                  style: t.textTheme.bodyMedium)
            else ...[
              Text('↪ ${swap.swapName}', style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.primary)),
              const SizedBox(height: 2),
              Text('${swap.shop} · ${swap.aisle} · ${formatMoney(swap.price, location)}',
                  style: t.textTheme.bodyMedium),
              const SizedBox(height: 4),
              Row(children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(value: swap.authenticity / 100, minHeight: 8),
                  ),
                ),
                const SizedBox(width: 8),
                Text(context.tr('authenticity_pct', {'n': swap.authenticity}), style: t.textTheme.labelMedium),
              ]),
              if (swap.note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('💡 ${swap.note}', style: t.textTheme.bodySmall),
                ),
            ],
            if (where != null && where.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('📍 ${context.tr('find_original')}: $where', style: t.textTheme.bodySmall),
              ),
          ]),
        ),
      ),
    );
  }
}
