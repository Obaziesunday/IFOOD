import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/family_recipe.dart';
import '../models/page.dart';
import '../models/taste_dna.dart';
import '../services/auth_service.dart';
import '../services/firebase_bootstrap.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/v23_providers.dart';
import '../widgets/family_widgets.dart';
import 'grandma_capture_screen.dart';
import 'grandma_review_screen.dart';
import 'profile_screen.dart' show ProfileAvatar;
import 'store_screens.dart';

/// Screen 19 — My Taste Passport: Taste DNA, family recipes, favourite shops, cooks, countries.
/// Share (read-only link, no login needed), Export and Restore on a new phone.
class TastePassportScreen extends StatelessWidget {
  const TastePassportScreen({super.key});

  Map<String, dynamic> _public(BuildContext context) {
    final fam = context.read<FamilyProvider>();
    final lib = context.read<LibraryProvider>();
    final stores = context.read<StoreProvider>();
    // Never a private recipe: verified family / community recipes first.
    final shared = fam.all.where((r) => r.privacy != FamilyPrivacy.private).toList()
      ..sort((a, b) => (b.isVerified ? 1 : 0) - (a.isVerified ? 1 : 0));
    return {
      'n': context.read<AuthService>().displayName,
      'd': context.read<TasteDnaProvider>().dna.toJson(),
      'c': lib.dishesCooked,
      'k': lib.countriesCooked.toList(),
      'g': fam.all.length,
      'v': fam.verifiedCount,
      's': [for (final id in stores.favourites) stores.byId(id)?.name].whereType<String>().toList(),
      'r': [for (final r in shared.take(3)) r.toShareJson()],
    };
  }

  Future<void> _share(BuildContext context) async {
    final data = _public(context);
    final uid = context.read<AuthService>().uid;
    if (FirebaseBootstrap.ready && uid != null && !uid.startsWith('local-')) {
      FirebaseFirestore.instance.collection('taste_passport').doc(uid).set({'public': data, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true)).catchError((_) {});
    }
    final link = '${appBaseUrl()}?passport=${encodeLinkData(data)}';
    await SharePlus.instance.share(ShareParams(text: context.tr('tp_share_msg', {'link': link})));
  }

  Map<String, dynamic> _backup(BuildContext context) => {
        'v': 1,
        'dna': context.read<TasteDnaProvider>().dna.toJson(),
        'pantry': context.read<PantryInventoryProvider>().items.map((e) => e.toJson()).toList(),
        'saved': context.read<LibraryProvider>().saved,
        'myPantry': context.read<LibraryProvider>().myPantry.toList(),
        'stores': context.read<StoreProvider>().favourites.toList(),
        'city': context.read<StoreProvider>().city,
        'family': context.read<FamilyProvider>().all.map((e) => e.toJson()).toList(),
      };

  Future<void> _export(BuildContext context) async {
    final code = encodeLinkData(_backup(context));
    final uid = context.read<AuthService>().uid;
    if (FirebaseBootstrap.ready && uid != null && !uid.startsWith('local-')) {
      FirebaseFirestore.instance.collection('taste_passport').doc(uid).set({'backup': _backup(context), 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true)).catchError((_) {});
    }
    await Clipboard.setData(ClipboardData(text: code));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('tp_exported'))));
    await SharePlus.instance.share(ShareParams(text: context.tr('tp_backup_msg', {'code': code})));
  }

  Future<void> _restore(BuildContext context) async {
    Map<String, dynamic>? data;
    final uid = context.read<AuthService>().uid;
    if (FirebaseBootstrap.ready && uid != null && !uid.startsWith('local-')) {
      try {
        final d = await FirebaseFirestore.instance.collection('taste_passport').doc(uid).get();
        final b = d.data()?['backup'];
        if (b is Map) data = Map<String, dynamic>.from(b);
      } catch (_) {}
    }
    if (data == null && context.mounted) {
      final c = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.tr('tp_restore')),
          content: TextField(controller: c, maxLines: 4, decoration: InputDecoration(hintText: ctx.tr('tp_paste_code'))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('tp_restore'))),
          ],
        ),
      );
      if (ok != true) return;
      data = decodeLinkData(c.text.trim().replaceAll(RegExp(r'^.*?:\s*'), '').trim()) ?? decodeLinkData(c.text.trim());
    }
    if (!context.mounted) return;
    if (data == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('tp_restore_failed'))));
      return;
    }
    if (data['dna'] is Map) context.read<TasteDnaProvider>().restore(data['dna'] as Map);
    if (data['pantry'] is List) context.read<PantryInventoryProvider>().restore(data['pantry'] as List);
    final lib = context.read<LibraryProvider>();
    for (final id in (data['saved'] as List? ?? const [])) {
      if (!lib.isSaved('$id')) lib.toggleSaved('$id');
    }
    for (final k in (data['myPantry'] as List? ?? const [])) {
      if (!lib.myPantry.contains('$k')) lib.togglePantry('$k');
    }
    final stores = context.read<StoreProvider>();
    stores.restoreFavs((data['stores'] as List? ?? const []).map((e) => '$e'));
    if ('${data['city'] ?? ''}'.isNotEmpty) stores.setCity('${data['city']}');
    final fam = context.read<FamilyProvider>();
    for (final f in (data['family'] as List? ?? const []).whereType<Map>()) {
      final r = FamilyRecipe.fromJson(f);
      if (fam.byId(r.id) == null) await fam.save(r);
    }
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('tp_restored'))));
  }

  @override
  Widget build(BuildContext context) {
    final dna = context.watch<TasteDnaProvider>().dna;
    final lib = context.watch<LibraryProvider>();
    final fam = context.watch<FamilyProvider>();
    final stores = context.watch<StoreProvider>();
    final content = context.read<ContentProvider>();
    final auth = context.watch<AuthService>();
    return Scaffold(
      backgroundColor: Ds.cream,
      appBar: AppBar(title: Text(context.tr('tp_title'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
        Row(children: [
          const ProfileAvatar(radius: 30),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(auth.displayName.isEmpty ? context.tr('tp_title') : auth.displayName, style: Ds.serif(26)),
              Text(context.tr('tp_skill_${dna.skillLevel}'), style: Ds.redLabel),
            ]),
          ),
        ]),
        const SizedBox(height: 18),
        PassportBody(
          dna: dna,
          cooks: lib.dishesCooked,
          countries: lib.countriesCooked.toList(),
          grandma: fam.all.length,
          verified: fam.verifiedCount,
          shops: [for (final id in stores.favourites) stores.byId(id)?.name].whereType<String>().toList(),
        ),
        const SizedBox(height: 16),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.location_city_rounded),
          title: Text(stores.city.isEmpty ? context.tr('st_set_city') : stores.city),
          subtitle: Text(context.tr('tp_city_sub')),
          trailing: const Icon(Icons.edit_rounded, size: 18),
          onTap: () async {
            final c = await pickCity(context, stores.cities);
            if (c == null || !context.mounted) return;
            stores.setCity(c);
            final n = stores.storesIn(c);
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(ctx.tr('tp_welcome_city', {'city': c})),
                content: Text(n == 0 ? ctx.tr('tp_no_shops_yet', {'city': c}) : ctx.tr('tp_shops_near', {'n': n, 'city': c})),
                actions: [
                  if (n == 0)
                    TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        showAddStore(context, city: c);
                      },
                      child: Text(ctx.tr('st_add_store')),
                    ),
                  FilledButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      if (n > 0) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StoreSearchScreen(initialIngredient: 'Scotch bonnet')));
                    },
                    child: Text(ctx.tr(n == 0 ? 'ok' : 'tp_see_shops')),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Text(context.tr('gm_family_recipes'), style: Ds.serif(22))),
          TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FamilyRecipesScreen())),
            child: Text(context.tr('see_all')),
          ),
        ]),
        if (fam.all.isEmpty)
          SoftCard(
            color: Ds.peach,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GrandmaCaptureScreen())),
            child: Text(context.tr('tp_no_family'), style: const TextStyle(fontSize: 15)),
          )
        else
          for (final r in fam.all.take(3)) FamilyRecipeTile(recipe: r),
        if (stores.favourites.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(context.tr('tp_fav_shops'), style: Ds.serif(22)),
          for (final id in stores.favourites)
            if (stores.byId(id) != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.storefront_rounded),
                title: Text(stores.byId(id)!.name),
                subtitle: Text(stores.byId(id)!.address),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => StoreDetailScreen(store: stores.byId(id)!))),
              ),
        ],
        const SizedBox(height: 22),
        SizedBox(height: 54, child: FilledButton.icon(onPressed: () => _share(context), icon: const Icon(Icons.ios_share_rounded), label: Text(context.tr('tp_share')))),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: () => _export(context), icon: const Icon(Icons.download_rounded), label: Text(context.tr('tp_export')))),
          const SizedBox(width: 10),
          Expanded(child: OutlinedButton.icon(onPressed: () => _restore(context), icon: const Icon(Icons.restore_rounded), label: Text(context.tr('tp_restore')))),
        ]),
        const SizedBox(height: 8),
        Text(context.tr('tp_privacy_note', {'n': content.countries.length}), style: const TextStyle(color: Ds.grey, fontSize: 12.5)),
      ]),
    );
  }
}

/// DNA bars + counts (shared by the owner's passport and the public read-only view).
class PassportBody extends StatelessWidget {
  const PassportBody({super.key, required this.dna, required this.cooks, required this.countries, required this.grandma, required this.verified, required this.shops});
  final TasteDna dna;
  final int cooks;
  final List<String> countries;
  final int grandma;
  final int verified;
  final List<String> shops;

  Widget _bar(BuildContext context, String label, double v, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Text(label, style: const TextStyle(fontWeight: FontWeight.w600)), const Spacer(), Text(value, style: const TextStyle(color: Ds.grey))]),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: v.clamp(0.02, 1), minHeight: 9, color: Ds.ink, backgroundColor: Ds.creamDeep),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final content = context.read<ContentProvider>();
    double three(String v, String lo, String hi) => v == lo ? 0.2 : (v == hi ? 1 : 0.6);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        for (final (n, k) in [(cooks, 'tp_cooks'), (countries.length, 'tp_countries'), (grandma, 'tp_grandma'), (verified, 'tp_verified')])
          Expanded(
            child: Column(children: [
              Text('$n', style: Ds.serif(26)),
              Text(context.tr(k), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Ds.grey)),
            ]),
          ),
      ]),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Ds.rCard)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr('tp_dna'), style: Ds.serif(20)),
          const SizedBox(height: 12),
          _bar(context, '🌶️ ${context.tr('fb_spice')}', dna.spice / 10, '${dna.spice.toStringAsFixed(0)}/10'),
          _bar(context, '🧂 ${context.tr('fb_salt')}', dna.salt / 10, '${dna.salt.toStringAsFixed(0)}/10'),
          _bar(context, '🥣 ${context.tr('fb_thickness')}', three(dna.thickness, 'thin', 'thick'), context.tr('dna_${dna.thickness}')),
          _bar(context, '🫒 ${context.tr('dna_oil')}', three(dna.oil, 'less', 'more'), context.tr('dna_oil_${dna.oil}')),
          _bar(context, '🏺 ${context.tr('dna_authenticity')}', dna.authenticity / 100, '${dna.authenticity}%'),
          Row(children: [
            Text('🔥 ${context.tr('stove_${dna.stoveType}')}'),
            const SizedBox(width: 16),
            Text('👩‍🍳 ${context.tr('tp_skill_${dna.skillLevel}')}'),
          ]),
        ]),
      ),
      if (countries.isNotEmpty) ...[
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final c in countries)
            Chip(label: Text('${content.country(c)?.flagEmoji ?? ''} ${content.country(c)?.localizedName(context.lang) ?? c}'), backgroundColor: Ds.sage, side: BorderSide.none),
        ]),
      ],
      if (shops.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text('🛒 ${shops.join(' · ')}', style: const TextStyle(color: Ds.grey)),
      ],
    ]);
  }
}

class FamilyRecipeTile extends StatelessWidget {
  const FamilyRecipeTile({super.key, required this.recipe, this.readOnly = false});
  final FamilyRecipe recipe;
  final bool readOnly;
  @override
  Widget build(BuildContext context) {
    final country = context.read<ContentProvider>().country(recipe.countryId);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        color: Colors.white,
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => readOnly ? FamilyRecipeViewScreen(recipe: recipe) : GrandmaReviewScreen(recipeId: recipe.id),
        )),
        child: Row(children: [
          CircleAvatar(radius: 24, backgroundColor: Ds.peach, child: Text(country?.flagEmoji ?? '👵', style: const TextStyle(fontSize: 22))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(recipe.title, style: Ds.serif(18)),
              const SizedBox(height: 4),
              FamilyStatusBadge(recipe: recipe),
            ]),
          ),
          if (!readOnly) Icon(switch (recipe.privacy) { FamilyPrivacy.private => Icons.lock_outline_rounded, FamilyPrivacy.family => Icons.family_restroom_rounded, FamilyPrivacy.community => Icons.public_rounded }, color: Ds.grey),
        ]),
      ),
    );
  }
}

/// All my Grandma Mode recipes (paginated).
class FamilyRecipesScreen extends StatefulWidget {
  const FamilyRecipesScreen({super.key});
  @override
  State<FamilyRecipesScreen> createState() => _FamilyRecipesScreenState();
}

class _FamilyRecipesScreenState extends State<FamilyRecipesScreen> {
  final List<FamilyRecipe> _items = [];
  Object? _cursor;
  bool _more = true, _loading = false;
  int _seen = -1;

  Future<void> _load({bool reset = false}) async {
    if (_loading || (!_more && !reset)) return;
    final fam = context.read<FamilyProvider>();
    _loading = true;
    final PageResult<FamilyRecipe> p = await fam.repo.mine(fam.uid, cursor: reset ? null : _cursor, limit: kPageSize);
    if (!mounted) return;
    setState(() {
      if (reset) _items.clear();
      _items.addAll(p.items);
      _cursor = p.cursor;
      _more = p.hasMore;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fam = context.watch<FamilyProvider>();
    // Reload when a recipe was added / changed elsewhere.
    final sig = fam.all.fold<int>(fam.all.length, (a, r) => a ^ r.updatedAt.millisecondsSinceEpoch);
    if (sig != _seen) {
      _seen = sig;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load(reset: true));
    }
    return Scaffold(
      backgroundColor: Ds.cream,
      appBar: AppBar(title: Text(context.tr('gm_family_recipes'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GrandmaCaptureScreen())),
        icon: const Icon(Icons.mic_rounded),
        label: Text(context.tr('gm_new')),
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) _load();
          return false;
        },
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 100), children: [
          if (_items.isEmpty && !_loading) Padding(padding: const EdgeInsets.all(24), child: Text(context.tr('tp_no_family'), textAlign: TextAlign.center)),
          for (final r in _items) FamilyRecipeTile(recipe: r),
          if (_loading) const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
        ]),
      ),
    );
  }
}

/// What someone sees from a shared passport link (no login).
class PassportViewScreen extends StatelessWidget {
  const PassportViewScreen({super.key, required this.data});
  final Map<String, dynamic> data;
  @override
  Widget build(BuildContext context) {
    // Links come from outside the app: read every field defensively so a damaged link never crashes.
    List<dynamic> list(Object? v) => v is List ? v : const [];
    int count(Object? v) => v is num ? v.toInt() : (v is List ? v.length : int.tryParse('${v ?? ''}') ?? 0);
    final recipes = <FamilyRecipe>[
      for (final m in list(data['r']).whereType<Map>()) ?_tryRecipe(m),
    ];
    final dnaRaw = data['d'];
    final name = '${data['n'] ?? ''}';
    return Scaffold(
      backgroundColor: Ds.cream,
      appBar: AppBar(title: Text(context.tr('tp_title'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
        Text(name.isEmpty ? context.tr('tp_someone') : context.tr('tp_passport_of', {'name': name}), style: Ds.serif(28)),
        const SizedBox(height: 14),
        PassportBody(
          dna: _tryDna(dnaRaw),
          cooks: count(data['c']),
          countries: list(data['k']).map((e) => '$e').toList(),
          grandma: count(data['g']),
          verified: count(data['v']),
          shops: list(data['s']).map((e) => '$e').toList(),
        ),
        if (recipes.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(context.tr('gm_family_recipes'), style: Ds.serif(22)),
          const SizedBox(height: 8),
          for (final r in recipes) FamilyRecipeTile(recipe: r, readOnly: true),
        ],
      ]),
    );
  }
}

FamilyRecipe? _tryRecipe(Map m) {
  try {
    return FamilyRecipe.fromShareJson(Map<String, dynamic>.from(m));
  } catch (_) {
    return null;
  }
}

TasteDna _tryDna(Object? v) {
  try {
    return TasteDna.fromJson(v is Map ? Map<String, dynamic>.from(v) : const {});
  } catch (_) {
    return TasteDna.fromJson(const {});
  }
}

/// Kept for restoring from a JSON string (used by tests).
Map<String, dynamic>? parseBackup(String s) => decodeLinkData(s) ?? (() {
      try {
        return Map<String, dynamic>.from(jsonDecode(s) as Map);
      } catch (_) {
        return null;
      }
    })();
