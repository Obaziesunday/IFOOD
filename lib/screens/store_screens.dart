import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../core/text_utils.dart';
import '../core/units.dart';
import '../data/ingredient_catalog.dart';
import '../data/v23_repository.dart';
import '../models/page.dart';
import '../models/recipe.dart';
import '../models/store.dart';
import '../services/fridge_matcher.dart' show isStaple;
import '../services/shopping_service.dart' show priceLocation;
import '../state/settings_provider.dart';
import '../state/v23_providers.dart';

/// "23 mins ago" / "yesterday".
String agoLabel(BuildContext context, DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return context.tr('ago_now');
  if (d.inMinutes < 60) return context.tr('ago_min', {'n': d.inMinutes});
  if (d.inHours < 24) return context.tr('ago_hours', {'n': d.inHours});
  if (d.inDays == 1) return context.tr('ago_yesterday');
  return context.tr('ago_days', {'n': d.inDays});
}

String currencyFor(String country) => switch (country) { 'uk' => 'GBP', 'us' => 'USD', 'nigeria' => 'NGN', _ => '' };
String priceLocFor(String country) => switch (country) { 'uk' => 'uk', 'us' => 'us', 'nigeria' => 'ng', _ => 'uk' };

/// Pulls "scotch bonnet" and "London" out of "Where do I find Scotch Bonnet in London?".
({String ingredient, String city}) parseStoreQuery(String q, List<String> cities) {
  final n = normalize(q);
  var city = '';
  for (final c in {...cities, ...kCityCentres.keys}) {
    if (' $n '.contains(' ${normalize(c)} ')) city = titleCase(c);
  }
  var rest = n;
  if (city.isNotEmpty) rest = rest.replaceAll(normalize(city), ' ');
  rest = rest
      .replaceAll(RegExp(r'\b(where|do|can|i|find|buy|get|to|in|near|me|the|some|shop|shops|store|stores|sells?|selling|who|is|there|a|an|for|around)\b'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  // Prefer a known ingredient name inside what's left.
  final known = [...kAllCatalogIngredients]..sort((a, b) => b.length.compareTo(a.length));
  for (final k in known) {
    if (' $rest '.contains(' ${normalize(k)} ')) return (ingredient: k, city: city);
  }
  return (ingredient: titleCase(rest), city: city);
}

enum StoreSort { nearest, cheapest, inStock }

class _Row {
  _Row(this.store, this.inv, this.distance, this.sells);
  final Store store;
  final StoreInventory? inv;
  final double? distance;
  final int sells;
}

/// F14 — "Where do I find Scotch Bonnet in London?" → shops, with live stock from confirmations.
class StoreSearchScreen extends StatefulWidget {
  const StoreSearchScreen({super.key, this.initialIngredient = '', this.initialQuery = ''});
  final String initialIngredient;
  final String initialQuery;
  @override
  State<StoreSearchScreen> createState() => _StoreSearchScreenState();
}

class _StoreSearchScreenState extends State<StoreSearchScreen> {
  late final TextEditingController _q;
  String _ingredient = '';
  String _city = '';
  bool _inStockOnly = false;
  StoreSort _sort = StoreSort.nearest;
  final List<_Row> _rows = [];
  Object? _cursor;
  bool _hasMore = true;
  bool _loading = false;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    final stores = context.read<StoreProvider>();
    _city = stores.city;
    _q = TextEditingController(text: widget.initialQuery.isNotEmpty ? widget.initialQuery : widget.initialIngredient);
    WidgetsBinding.instance.addPostFrameCallback((_) => _submit());
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _submit() {
    final stores = context.read<StoreProvider>();
    final p = parseStoreQuery(_q.text, stores.cities);
    setState(() {
      _ingredient = p.ingredient;
      if (p.city.isNotEmpty) _city = p.city;
      _rows.clear();
      _cursor = null;
      _hasMore = true;
      _gen++;
    });
    if (p.city.isNotEmpty && stores.city.isEmpty) stores.setCity(p.city);
    _more();
  }

  /// Loads the next page (limit + startAfter) and adds its live stock.
  Future<void> _more() async {
    if (_loading || !_hasMore) return;
    final gen = _gen;
    final stores = context.read<StoreProvider>();
    setState(() => _loading = true);
    try {
      final page = await stores.repo.storesPage(city: _city, cursor: _cursor, limit: kPageSize);
      final id = StoreRepository.ingredientId(_ingredient);
      final rows = <_Row>[];
      for (final s in page.items) {
        final inv = _ingredient.isEmpty ? null : await stores.repo.inventory(s.id, id);
        final sells = StoreProvider.sells(s, _ingredient);
        if (sells == 0 && inv?.inStock != true) continue;
        rows.add(_Row(s, inv, stores.distanceTo(s), sells));
      }
      if (!mounted || gen != _gen) return;
      setState(() {
        _rows.addAll(rows);
        _cursor = page.cursor;
        _hasMore = page.hasMore;
      });
      // Keep filling the screen while whole pages are filtered out.
      if (_hasMore && _rows.length < 8) {
        _loading = false;
        await _more();
      }
    } catch (_) {
      if (mounted) setState(() => _hasMore = false);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<_Row> get _visible {
    final now = DateTime.now();
    final list = _rows.where((r) => !_inStockOnly || r.inv?.status(now) == StockStatus.inStock).toList();
    int stockRank(_Row r) => switch (r.inv?.status(now)) { StockStatus.inStock => 0, StockStatus.stale => 1, null || StockStatus.unknown => 2, StockStatus.soldOut => 3 };
    list.sort((a, b) => switch (_sort) {
          StoreSort.nearest => (a.distance ?? 9e9).compareTo(b.distance ?? 9e9),
          StoreSort.cheapest => (a.inv?.price ?? 9e12).compareTo(b.inv?.price ?? 9e12),
          StoreSort.inStock => stockRank(a) != stockRank(b) ? stockRank(a) - stockRank(b) : b.sells - a.sells,
        });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final stores = context.watch<StoreProvider>();
    final rows = _visible;
    return Scaffold(
      backgroundColor: Ds.cream,
      appBar: AppBar(title: Text(context.tr('st_where_to_buy'))),
      body: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) _more();
          return false;
        },
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          TextField(
            controller: _q,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: context.tr('st_search_hint'),
              suffixIcon: IconButton(tooltip: context.tr('search_label'), icon: const Icon(Icons.arrow_forward_rounded), onPressed: _submit),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              ActionChip(
                avatar: const Icon(Icons.location_city_rounded, size: 18),
                label: Text(_city.isEmpty ? context.tr('st_everywhere') : _city),
                onPressed: () async {
                  final c = await pickCity(context, stores.cities);
                  if (c == null) return;
                  stores.setCity(c);
                  _city = c;
                  _submit();
                },
              ),
              const SizedBox(width: 8),
              FilterChip(label: Text(context.tr('st_in_stock_only')), selected: _inStockOnly, onSelected: (v) => setState(() => _inStockOnly = v)),
              const SizedBox(width: 8),
              for (final s in StoreSort.values) ...[
                ChoiceChip(label: Text(context.tr('st_sort_${s.name}')), selected: _sort == s, onSelected: (_) => setState(() => _sort = s)),
                const SizedBox(width: 8),
              ],
            ]),
          ),
          const SizedBox(height: 12),
          if (_ingredient.isNotEmpty)
            Text(context.tr(_city.isEmpty ? 'st_results_for' : 'st_results_for_in', {'x': _ingredient, 'city': _city}), style: Ds.serif(22)),
          const SizedBox(height: 8),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: StoreCard(store: r.store, ingredient: _ingredient, inventory: r.inv, distance: r.distance, sells: r.sells),
            ),
          if (_loading) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
          if (!_loading && rows.isEmpty)
            SoftCard(
              color: Colors.white,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.tr(_inStockOnly ? 'st_none_in_stock' : 'st_no_live_data'), style: Ds.serif(19)),
                const SizedBox(height: 6),
                Text(context.tr('st_be_first')),
              ]),
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => showAddStore(context, city: _city),
            icon: const Icon(Icons.add_business_rounded),
            label: Text(context.tr('st_add_store')),
          ),
          const SizedBox(height: 10),
          Text(context.tr('st_honest_note'), style: const TextStyle(color: Ds.grey, fontSize: 12.5)),
        ]),
      ),
    );
  }
}

Future<String?> pickCity(BuildContext context, List<String> cities) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final other = TextEditingController();
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SafeArea(
            child: ListView(shrinkWrap: true, children: [
              ListTile(title: Text(ctx.tr('st_your_city'), style: Ds.serif(20))),
              for (final c in {...cities, 'Manchester', 'Birmingham'}.toList()..sort())
                ListTile(title: Text(c), onTap: () => Navigator.pop(ctx, c)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: TextField(
                  controller: other,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(hintText: ctx.tr('st_other_city')),
                  onSubmitted: (v) => Navigator.pop(ctx, v.trim().isEmpty ? null : titleCase(v.trim())),
                ),
              ),
            ]),
          ),
        );
      },
    );

/// Stock badge: "In Stock ✅ — Confirmed 23 mins ago by 3 people" / "Sold Out ❌" /
/// "Last seen yesterday — Call to confirm" / "No live data yet. Be the first to confirm".
class StockBadge extends StatelessWidget {
  const StockBadge({super.key, required this.inventory});
  final StoreInventory? inventory;
  @override
  Widget build(BuildContext context) {
    final inv = inventory;
    final status = inv?.status(DateTime.now()) ?? StockStatus.unknown;
    final (bg, text) = switch (status) {
      StockStatus.inStock => (Ds.mint, context.tr(inv!.confirmCount == 1 ? 'st_in_stock_1' : 'st_in_stock', {'ago': agoLabel(context, inv.lastConfirmedAt!), 'n': inv.confirmCount})),
      StockStatus.soldOut => (Ds.blush, context.tr('st_sold_out', {'ago': agoLabel(context, inv!.lastConfirmedAt!)})),
      StockStatus.stale => (Ds.butter, context.tr('st_last_seen', {'ago': agoLabel(context, inv!.lastConfirmedAt!)})),
      StockStatus.unknown => (Ds.creamDeep, context.tr('st_no_data_yet')),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Ds.ink)),
    );
  }
}

class StoreCard extends StatelessWidget {
  const StoreCard({super.key, required this.store, required this.ingredient, this.inventory, this.distance, this.sells = 1});
  final Store store;
  final String ingredient;
  final StoreInventory? inventory;
  final double? distance;
  final int sells;
  @override
  Widget build(BuildContext context) {
    final stores = context.watch<StoreProvider>();
    final loc = priceLocFor(store.country);
    return SoftCard(
      color: Colors.white,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => StoreDetailScreen(store: store, ingredient: ingredient))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(store.name, style: Ds.serif(19)),
              const SizedBox(height: 2),
              Text(store.address, style: const TextStyle(color: Ds.grey, fontSize: 13)),
              if (distance != null)
                Text(context.tr('st_km_from', {'km': kmText(store, distance!), 'city': stores.city}), style: const TextStyle(color: Ds.grey, fontSize: 12.5)),
            ]),
          ),
          IconButton(
            tooltip: context.tr('st_favourite'),
            icon: Icon(stores.isFav(store.id) ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: stores.isFav(store.id) ? Ds.red : Ds.ink),
            onPressed: () => stores.toggleFav(store.id),
          ),
        ]),
        if (ingredient.isNotEmpty) ...[
          const SizedBox(height: 8),
          StockBadge(inventory: inventory),
          if (inventory?.price != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(context.tr('st_price', {'x': ingredient, 'price': formatMoney(inventory!.price!, loc)}), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          if (sells == 2 && inventory == null)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(context.tr('st_listed_sells', {'x': ingredient}), style: const TextStyle(fontSize: 12.5, color: Ds.grey))),
        ],
      ]),
    );
  }
}

/// Screen 18 — Store Detail + Confirm Stock.
class StoreDetailScreen extends StatefulWidget {
  const StoreDetailScreen({super.key, required this.store, this.ingredient = ''});
  final Store store;
  final String ingredient;
  @override
  State<StoreDetailScreen> createState() => _StoreDetailScreenState();
}

class _StoreDetailScreenState extends State<StoreDetailScreen> {
  late String _ingredient = widget.ingredient;
  StoreInventory? _inv;
  List<StoreInventory> _others = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = context.read<StoreProvider>().repo;
    final inv = _ingredient.isEmpty ? null : await repo.inventory(widget.store.id, StoreRepository.ingredientId(_ingredient));
    final others = await repo.inventoryForStore(widget.store.id);
    if (mounted) {
      setState(() {
        _inv = inv;
        _others = others;
      });
    }
  }

  Future<void> _confirm(ConfirmKind kind) async {
    final stores = context.read<StoreProvider>();
    if (_ingredient.isEmpty) {
      final x = await _askIngredient();
      if (x == null || !mounted) return;
      setState(() => _ingredient = x);
    }
    double? price;
    if (kind == ConfirmKind.price) {
      final c = TextEditingController(text: _inv?.price?.toString() ?? '');
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.tr('st_new_price', {'x': _ingredient})),
          content: TextField(controller: c, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(prefixText: '${currencyFor(widget.store.country)} ')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('save'))),
          ],
        ),
      );
      price = double.tryParse(c.text.trim().replaceAll(',', '.'));
      if (ok != true || price == null || price <= 0) return;
    }
    final inv = await stores.repo.confirm(Confirmation(
      storeId: widget.store.id,
      ingredientId: StoreRepository.ingredientId(_ingredient),
      kind: kind,
      at: DateTime.now(),
      price: price,
      currency: currencyFor(widget.store.country),
      userId: stores.uid ?? '',
    ));
    if (!mounted) return;
    setState(() => _inv = inv);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('st_thanks'))));
    _load();
  }

  Future<String?> _askIngredient() {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('st_which_ingredient')),
        content: TextField(controller: c, autofocus: true, decoration: InputDecoration(hintText: ctx.tr('st_ingredient_hint'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim().isEmpty ? null : titleCase(c.text.trim())), child: Text(ctx.tr('ok'))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final stores = context.watch<StoreProvider>();
    final loc = priceLocFor(s.country);
    final history = _inv?.priceHistory ?? const <PricePoint>[];
    return Scaffold(
      backgroundColor: Ds.cream,
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: context.tr('st_favourite'),
            icon: Icon(stores.isFav(s.id) ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: stores.isFav(s.id) ? Ds.red : Ds.ink),
            onPressed: () => stores.toggleFav(s.id),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        Text('${s.area.isNotEmpty ? '${s.area} · ' : ''}${s.city}'.toUpperCase(), style: Ds.redLabel),
        const SizedBox(height: 6),
        Text(s.name, style: Ds.serif(30)),
        const SizedBox(height: 8),
        Text(s.address, style: const TextStyle(fontSize: 15)),
        if (stores.distanceTo(s) != null)
          Text(context.tr('st_km_from', {'km': kmText(s, stores.distanceTo(s)!), 'city': stores.city}), style: const TextStyle(color: Ds.grey)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: () => launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent('${s.name} ${s.address}')}'), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.directions_rounded),
            label: Text(context.tr('st_directions')),
          ),
          if (s.phone.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse('tel:${s.phone.replaceAll(RegExp(r'[^0-9+]'), '')}')),
              icon: const Icon(Icons.call_rounded),
              label: Text(context.tr('st_call')),
            ),
          if (s.website.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse(s.website.startsWith('http') ? s.website : 'https://${s.website}'), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.public_rounded),
              label: Text(context.tr('st_website')),
            ),
        ]),
        if (s.carries.isNotEmpty) ...[
          const SizedBox(height: 16),
          CapsLabel(context.tr('st_known_for')),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in s.carries)
              ActionChip(
                label: Text(titleCase(c)),
                backgroundColor: _ingredient.toLowerCase() == c ? Ds.ink : Ds.sage,
                labelStyle: TextStyle(color: _ingredient.toLowerCase() == c ? Colors.white : Ds.ink),
                side: BorderSide.none,
                onPressed: () {
                  setState(() => _ingredient = titleCase(c));
                  _load();
                },
              ),
          ]),
        ],
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Ds.rCard)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_ingredient.isEmpty ? context.tr('st_confirm_stock') : _ingredient, style: Ds.serif(22)),
            const SizedBox(height: 8),
            StockBadge(inventory: _inv),
            if (_inv?.status(DateTime.now()) == StockStatus.stale && s.phone.isNotEmpty)
              TextButton.icon(
                onPressed: () => launchUrl(Uri.parse('tel:${s.phone.replaceAll(RegExp(r'[^0-9+]'), '')}')),
                icon: const Icon(Icons.call_rounded),
                label: Text(context.tr('st_call_to_confirm')),
              ),
            if (_inv?.price != null) ...[
              const SizedBox(height: 10),
              Text(formatMoney(_inv!.price!, loc), style: Ds.serif(26)),
            ],
            if (history.length > 1) ...[
              const SizedBox(height: 8),
              CapsLabel(context.tr('st_price_history')),
              for (final p in history.reversed.take(6))
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('${formatMoney(p.price, loc)} · ${agoLabel(context, p.at)}', style: const TextStyle(color: Ds.grey)),
                ),
            ],
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton(onPressed: () => _confirm(ConfirmKind.inStock), child: Text('${context.tr('st_still_in_stock')} ✅')),
              OutlinedButton(onPressed: () => _confirm(ConfirmKind.soldOut), child: Text('${context.tr('st_mark_sold_out')} ❌')),
              OutlinedButton(onPressed: () => _confirm(ConfirmKind.price), child: Text(context.tr('st_price_changed'))),
            ]),
          ]),
        ),
        if (_others.where((o) => StoreRepository.ingredientId(_ingredient) != o.ingredientId).isNotEmpty) ...[
          const SizedBox(height: 20),
          CapsLabel(context.tr('st_also_confirmed')),
          for (final o in _others.where((o) => StoreRepository.ingredientId(_ingredient) != o.ingredientId))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(titleCase(o.ingredientId.replaceAll('-', ' '))),
              subtitle: StockBadge(inventory: o),
              onTap: () {
                setState(() => _ingredient = titleCase(o.ingredientId.replaceAll('-', ' ')));
                _load();
              },
            ),
        ],
        const SizedBox(height: 20),
        if (s.seedData && s.source.isNotEmpty)
          InkWell(
            onTap: () => launchUrl(Uri.parse(s.source), mode: LaunchMode.externalApplication),
            child: Text(context.tr('st_source_note'), style: const TextStyle(color: Ds.grey, fontSize: 12.5, decoration: TextDecoration.underline)),
          ),
      ]),
    );
  }
}

Future<void> showAddStore(BuildContext context, {String city = ''}) async {
  final name = TextEditingController();
  final address = TextEditingController();
  final cityC = TextEditingController(text: city);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ctx.tr('st_add_store')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, autofocus: true, decoration: InputDecoration(labelText: ctx.tr('st_store_name'))),
          TextField(controller: address, decoration: InputDecoration(labelText: ctx.tr('st_store_address'))),
          TextField(controller: cityC, decoration: InputDecoration(labelText: ctx.tr('st_store_city'))),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('save'))),
      ],
    ),
  );
  if (ok != true || name.text.trim().isEmpty || !context.mounted) return;
  final stores = context.read<StoreProvider>();
  final loc = context.read<SettingsProvider>().location;
  await stores.repo.addStore(Store(
    id: 'user-${DateTime.now().millisecondsSinceEpoch}',
    name: name.text.trim(),
    address: address.text.trim(),
    area: '',
    city: titleCase(cityC.text.trim()),
    country: switch (loc) { 'us' => 'us', 'ng' => 'nigeria', 'gh' => 'ghana', _ => 'uk' },
    type: 'african_grocer',
    userAdded: true,
  ));
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('st_store_added'))));
}

/// Recipe Detail: "Where to buy near you" — shops for this recipe's harder-to-find ingredients.
class WhereToBuySection extends StatelessWidget {
  const WhereToBuySection({super.key, required this.recipe});
  final Recipe recipe;
  @override
  Widget build(BuildContext context) {
    final stores = context.watch<StoreProvider>();
    final loc = context.watch<SettingsProvider>().location;
    if (recipe.isDrink || stores.stores.isEmpty) return const SizedBox.shrink();
    final key = recipe.ingredients.where((i) => !isStaple(i) && i.pantryId != null).map((i) => i.name).toList();
    final items = key.isEmpty ? recipe.ingredients.where((i) => !isStaple(i)).take(3).map((i) => i.name).toList() : key;
    if (items.isEmpty) return const SizedBox.shrink();
    final country = switch (priceLocation(loc)) { 'us' => 'us', 'ng' => 'nigeria', _ => 'uk' };
    final city = stores.city;
    final near = stores.stores
        .where((s) => city.isNotEmpty ? s.city.toLowerCase() == city.toLowerCase() : s.country == country)
        .where((s) => items.any((i) => StoreProvider.sells(s, i) > 0))
        .toList()
      ..sort((a, b) => (stores.distanceTo(a) ?? 9e9).compareTo(stores.distanceTo(b) ?? 9e9));
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(context.tr('st_where_near_you'), style: Ds.serif(22))),
          TextButton(
            onPressed: () async {
              final c = await pickCity(context, stores.cities);
              if (c != null) stores.setCity(c);
            },
            child: Text(city.isEmpty ? context.tr('st_set_city') : city),
          ),
        ]),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final i in items.take(6))
            ActionChip(
              label: Text(i),
              backgroundColor: Ds.sage,
              side: BorderSide.none,
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => StoreSearchScreen(initialIngredient: i))),
            ),
        ]),
        const SizedBox(height: 8),
        if (near.isEmpty)
          Text(context.tr('st_no_live_data'), style: const TextStyle(color: Ds.grey))
        else
          for (final s in near.take(3))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(backgroundColor: Ds.creamDeep, child: Icon(Icons.storefront_rounded, color: Ds.ink)),
              title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text([s.area, if (stores.distanceTo(s) != null) '${kmText(s, stores.distanceTo(s)!)} km'].where((x) => x.isNotEmpty).join(' · ')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => StoreDetailScreen(store: s, ingredient: items.first))),
            ),
        if (near.length > 3)
          TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => StoreSearchScreen(initialIngredient: items.first))),
            child: Text(context.tr('st_see_all_n', {'n': near.length})),
          ),
      ]),
    );
  }
}

/// "5.2" for shops with an exact map pin; "~5" when only the area is known (no false precision).
String kmText(Store s, double km) => s.lat == null || s.lng == null ? '~${km.round()}' : km.toStringAsFixed(1);
