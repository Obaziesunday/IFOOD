import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../core/text_utils.dart';
import '../core/units.dart';
import '../data/ingredient_catalog.dart';
import '../models/recipe.dart';
import '../services/allergy_checker.dart';
import '../services/firebase_bootstrap.dart';
import '../services/fridge_matcher.dart';
import '../services/shopping_service.dart';
import '../services/vision_service.dart';
import '../state/allergy_provider.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/planner_provider.dart';
import '../state/settings_provider.dart';
import '../state/v23_providers.dart';
import '../widgets/food_image.dart';
import '../widgets/ifee_icon.dart';
import '../widgets/recipe_card.dart';
import 'cook_mode_screen.dart';
import 'store_screens.dart';

/// "Under £15" (or the local equivalent) for the budget filter.
double budgetLimit(String loc) => switch (priceLocation(loc)) { 'us' => 20, 'ng' => 15000, 'gh' => 150, _ => 15 };

enum _Stage { scan, inventory, results }

/// Screen 17 — Fridge-to-Plate (extends Fridge To Feast):
/// Scan (photo / gallery / manual checklist) → Inventory review → Recipes ranked by Match Score.
class FridgeScreen extends StatefulWidget {
  const FridgeScreen({super.key, this.startManual = false});
  final bool startManual;
  @override
  State<FridgeScreen> createState() => _FridgeScreenState();
}

class _FridgeScreenState extends State<FridgeScreen> {
  _Stage _stage = _Stage.scan;
  bool _manual = false;
  bool _detecting = false;
  Uint8List? _photo;
  List<DetectedIngredient> _detected = const [];
  final Set<String> _keep = {};
  final _search = TextEditingController();
  final _add = TextEditingController();
  final Set<String> _excluded = {};
  bool _usePantry = true;
  bool _expiringFirst = true;
  bool _underBudget = false;
  bool _hideUnsafe = false;
  Future<List<FridgeMatch>>? _results;
  bool _relaxed = false;

  PantryInventoryProvider get _inv => context.read<PantryInventoryProvider>();

  @override
  void initState() {
    super.initState();
    _manual = widget.startManual;
    // Carry over what the old Fridge picker remembered.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final old = context.read<LibraryProvider>().fridge;
      if (_inv.items.isEmpty && old.isNotEmpty) _inv.addAll(old);
      if (_inv.items.isNotEmpty && !widget.startManual) setState(() => _stage = _Stage.inventory);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _add.dispose();
    super.dispose();
  }

  void _sync() => context.read<LibraryProvider>().setFridge(_inv.names);

  Future<void> _snap(ImageSource source) async {
    final vision = context.read<VisionService>();
    try {
      final x = await ImagePicker().pickImage(source: source, maxWidth: 1024, imageQuality: 85);
      if (x == null || !mounted) return;
      final bytes = await x.readAsBytes();
      setState(() {
        _photo = bytes;
        _detecting = true;
        _detected = const [];
      });
      // Never spin forever: after 40 s fall back to ticking items by hand.
      final found = await vision.detectIngredients(bytes).timeout(const Duration(seconds: 40), onTimeout: () => null);
      if (!mounted) return;
      setState(() {
        _detecting = false;
        _detected = (found ?? const []).where((d) => !_inv.has(d.name)).toList();
        _keep
          ..clear()
          ..addAll(_detected.where((d) => d.confidence >= 0.15).map((d) => d.name));
        if (found == null || _detected.isEmpty) _manual = true;
      });
      _inv.logScan(source == ImageSource.camera ? 'camera' : 'gallery', [for (final d in found ?? const <DetectedIngredient>[]) d.name]);
    } catch (_) {
      if (mounted) {
        setState(() => _detecting = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('camera_unavailable'))));
      }
    }
  }

  void _confirmDetected() {
    _inv.addAll(_keep);
    _sync();
    setState(() {
      _detected = const [];
      _keep.clear();
      _stage = _Stage.inventory;
    });
  }

  void _find() {
    final content = context.read<ContentProvider>();
    final lib = context.read<LibraryProvider>();
    final loc = priceLocation(context.read<SettingsProvider>().location);
    final have = {for (final i in _inv.items) if (!_excluded.contains(i.name)) i.name};
    if (_usePantry) {
      for (final k in lib.myPantry) {
        have.add(k.startsWith('name:') ? k.substring(5) : k.split('-').skip(1).join(' '));
      }
    }
    _sync();
    setState(() {
      _stage = _Stage.results;
      _relaxed = false;
      _results = content.allRecipes().then((all) async {
        final food = all.where((r) => !r.isDrink).toList();
        // Never "No recipes found": relax the match step by step.
        for (final min in [FridgeMatcher.threshold, 50, 30, 1]) {
          final m = await FridgeMatcher.match(recipes: food, have: have, location: loc, pantryFor: content.pantryFor, minPercent: min);
          if (m.isNotEmpty) {
            _relaxed = min < FridgeMatcher.threshold;
            _logScores(m);
            return m;
          }
        }
        // Nothing overlaps at all: the quickest, shortest recipes.
        _relaxed = true;
        final quick = [...food]..sort((a, b) => a.ingredients.length.compareTo(b.ingredients.length));
        return [
          for (final r in quick.take(12))
            FridgeMatch(recipe: r, percent: 0, matched: 0, total: r.ingredients.length, missing: [for (final i in r.ingredients) if (!isStaple(i)) MissingItem(i, null)], viaSwap: const [], savedCost: 0),
        ];
      });
    });
  }

  /// recipe_match_scores (for "what can I cook" history).
  void _logScores(List<FridgeMatch> m) {
    final uid = _inv.uid;
    if (!FirebaseBootstrap.ready || uid == null || uid.startsWith('local-')) return;
    final batch = FirebaseFirestore.instance.batch();
    for (final x in m.take(20)) {
      batch.set(FirebaseFirestore.instance.collection('recipe_match_scores').doc('${uid}_${x.recipe.id}'), {
        'userId': uid,
        'recipeId': x.recipe.id,
        'score': x.percent,
        'missing': [for (final i in x.missing) i.ingredient.name],
        'computedAt': FieldValue.serverTimestamp(),
      });
    }
    batch.commit().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final step = _stage.index;
    return PopScope(
      canPop: _stage == _Stage.scan,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _stage = _Stage.values[step - 1]);
      },
      child: Scaffold(
        backgroundColor: Ds.cream,
        appBar: AppBar(
          title: Text(context.tr('ftp_title')),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(34),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Row(children: [
                for (final (i, k) in ['ftp_step_scan', 'ftp_step_review', 'ftp_step_cook'].indexed) ...[
                  if (i > 0) const Expanded(child: Divider(indent: 6, endIndent: 6)),
                  InkWell(
                    onTap: i < step || (i == 1 && _inv.items.isNotEmpty) ? () => i == 2 ? _find() : setState(() => _stage = _Stage.values[i]) : null,
                    child: Text('${i + 1}. ${context.tr(k)}',
                        style: TextStyle(fontWeight: i == step ? FontWeight.w800 : FontWeight.w500, color: i <= step ? Ds.ink : Ds.grey)),
                  ),
                ],
              ]),
            ),
          ),
        ),
        body: switch (_stage) {
          _Stage.scan => _scan(context),
          _Stage.inventory => _inventory(context),
          _Stage.results => _resultsView(context),
        },
      ),
    );
  }

  // ------------------------------------------------------------------ 1. scan

  Widget _scan(BuildContext context) {
    final t = Theme.of(context);
    final inv = context.watch<PantryInventoryProvider>();
    final q = normalize(_search.text);
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      Row(children: [
        Expanded(child: Text(context.tr('ftp_headline'), style: Ds.serif(28))),
        const IfeeIcon(pose: IfeePose.fridge, dimension: 96),
      ]),
      const SizedBox(height: 12),
      _BigAction(icon: Icons.photo_camera_rounded, label: context.tr('ftp_take_photo'), onTap: _detecting ? null : () => _snap(ImageSource.camera), dark: true),
      const SizedBox(height: 10),
      _BigAction(icon: Icons.photo_library_rounded, label: context.tr('ftp_upload_gallery'), onTap: _detecting ? null : () => _snap(ImageSource.gallery)),
      const SizedBox(height: 10),
      _BigAction(icon: Icons.checklist_rounded, label: context.tr('ftp_type_manually'), onTap: () => setState(() => _manual = !_manual)),
      if (_photo != null) ...[
        const SizedBox(height: 16),
        Row(children: [
          ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(_photo!, width: 72, height: 72, fit: BoxFit.cover)),
          const SizedBox(width: 12),
          Expanded(
            child: _detecting
                ? Row(children: [
                    const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(context.tr('fridge_detecting'))),
                  ])
                : Text(context.tr(_detected.isEmpty ? 'fridge_detect_failed' : 'fridge_detect_review')),
          ),
        ]),
      ],
      if (_detected.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(context.tr('fridge_detected_title', {'n': _detected.length}), style: t.textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final d in _detected)
            FilterChip(
              label: Text('${d.name} · ${(d.confidence * 100).round()}%'),
              selected: _keep.contains(d.name),
              onSelected: (_) => setState(() => _keep.contains(d.name) ? _keep.remove(d.name) : _keep.add(d.name)),
            ),
        ]),
        const SizedBox(height: 8),
        FilledButton(onPressed: _keep.isEmpty ? null : _confirmDetected, child: Text(context.tr('fridge_confirm_n', {'n': _keep.length}))),
      ],
      if (_manual) ...[
        const SizedBox(height: 18),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: context.tr('ftp_search_200', {'n': kAllCatalogIngredients.length})),
        ),
        for (final g in kIngredientCatalog.entries)
          if (g.value.any((i) => q.isEmpty || normalize(i).contains(q))) ...[
            const SizedBox(height: 12),
            CapsLabel(context.tr(g.key)),
            for (final i in g.value)
              if (q.isEmpty || normalize(i).contains(q))
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: inv.has(i),
                  title: Text(i, style: const TextStyle(fontSize: 15)),
                  onChanged: (v) {
                    v == true ? inv.add(i) : inv.remove(i);
                    _sync();
                  },
                ),
          ],
        if (q.isNotEmpty && !kAllCatalogIngredients.any((i) => normalize(i).contains(q)))
          ListTile(
            leading: const Icon(Icons.add_rounded),
            title: Text(context.tr('ftp_add_x', {'x': _search.text.trim()})),
            onTap: () {
              inv.add(titleCase(_search.text.trim()));
              _sync();
              _search.clear();
              setState(() {});
            },
          ),
      ],
      if (inv.items.isNotEmpty) ...[
        const SizedBox(height: 20),
        SizedBox(
          height: 54,
          child: FilledButton(
            onPressed: () => setState(() => _stage = _Stage.inventory),
            child: Text(context.tr('ftp_review_n', {'n': inv.items.length})),
          ),
        ),
      ],
    ]);
  }

  // ------------------------------------------------------------------ 2. inventory

  Future<void> _pickExpiry(InventoryItem i) async {
    final now = DateTime.now();
    final choice = await showModalBottomSheet<int>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(ctx.tr('ftp_expires_q', {'x': i.name}), style: Ds.serif(20))),
          for (final (d, k) in [(0, 'ftp_today'), (1, 'ftp_tomorrow'), (3, 'ftp_in_3_days'), (7, 'ftp_in_a_week')])
            ListTile(title: Text(ctx.tr(k)), onTap: () => Navigator.pop(ctx, d)),
          ListTile(title: Text(ctx.tr('ftp_no_date')), onTap: () => Navigator.pop(ctx, -1)),
        ]),
      ),
    );
    if (choice == null) return;
    _inv.update(i.name, expiresAt: choice < 0 ? null : DateTime(now.year, now.month, now.day + choice), clearExpiry: choice < 0);
  }

  String _expiryLabel(InventoryItem i) {
    final d = i.daysLeft(DateTime.now());
    if (d == null) return context.tr('ftp_set_expiry');
    if (d < 0) return context.tr('ftp_expired');
    if (d == 0) return context.tr('ftp_today');
    if (d == 1) return context.tr('ftp_tomorrow');
    return context.tr('ftp_in_n_days', {'n': d});
  }

  Widget _inventory(BuildContext context) {
    final inv = context.watch<PantryInventoryProvider>();
    final lib = context.watch<LibraryProvider>();
    final items = [...inv.items]..sort((a, b) => (a.daysLeft(DateTime.now()) ?? 99).compareTo(b.daysLeft(DateTime.now()) ?? 99));
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
          Text(context.tr('ftp_in_your_fridge', {'n': items.length}), style: Ds.serif(26)),
          const SizedBox(height: 4),
          Text(context.tr('ftp_review_sub'), style: const TextStyle(color: Ds.grey)),
          const SizedBox(height: 12),
          for (final i in items)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Ds.rCard)),
              child: Row(children: [
                Checkbox(
                  value: !_excluded.contains(i.name),
                  onChanged: (v) => setState(() => v == true ? _excluded.remove(i.name) : _excluded.add(i.name)),
                ),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                    InkWell(
                      onTap: () => _pickExpiry(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text('⏳ ${_expiryLabel(i)}',
                            style: TextStyle(fontSize: 12.5, color: (i.daysLeft(DateTime.now()) ?? 9) <= 1 ? Ds.red : Ds.grey, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ]),
                ),
                IconButton(
                  tooltip: context.tr('ftp_less'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.remove_rounded, size: 18),
                  onPressed: i.qty <= 1 ? null : () => inv.update(i.name, qty: i.qty - 1),
                ),
                Text(i.qty == i.qty.roundToDouble() ? '${i.qty.toInt()}' : '${i.qty}', style: const TextStyle(fontWeight: FontWeight.w700)),
                IconButton(
                  tooltip: context.tr('ftp_more'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  onPressed: () => inv.update(i.name, qty: i.qty + 1),
                ),
                IconButton(
                  tooltip: context.tr('remove'),
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  onPressed: () {
                    inv.remove(i.name);
                    _sync();
                  },
                ),
              ]),
            ),
          const SizedBox(height: 6),
          TextField(
            controller: _add,
            textInputAction: TextInputAction.done,
            onSubmitted: (v) {
              if (v.trim().isEmpty) return;
              inv.add(titleCase(v.trim()));
              _sync();
              _add.clear();
            },
            decoration: InputDecoration(prefixIcon: const Icon(Icons.add_rounded), hintText: context.tr('fridge_add_hint')),
          ),
          TextButton.icon(
            onPressed: () => setState(() {
              _stage = _Stage.scan;
              _manual = true;
            }),
            icon: const Icon(Icons.checklist_rounded),
            label: Text(context.tr('ftp_type_manually')),
          ),
          if (lib.myPantry.isNotEmpty)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _usePantry,
              onChanged: (v) => setState(() => _usePantry = v),
              title: Text(context.tr('fridge_include_pantry', {'n': lib.myPantry.length})),
            ),
          Text(context.tr('fridge_staples_note'), style: const TextStyle(color: Ds.grey, fontSize: 13)),
        ]),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: SizedBox(
            height: 56,
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: items.isEmpty ? null : _find,
              icon: const Icon(Icons.restaurant_menu_rounded),
              label: Text(context.tr('ftp_find')),
            ),
          ),
        ),
      ),
    ]);
  }

  // ------------------------------------------------------------------ 3. results

  Widget _resultsView(BuildContext context) {
    final loc = priceLocation(context.watch<SettingsProvider>().location);
    final inv = context.watch<PantryInventoryProvider>();
    final expiring = inv.expiring();
    final allergy = context.watch<AllergyProvider>().profile;
    return FutureBuilder<List<FridgeMatch>>(
      future: _results,
      builder: (ctx, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const IfeeLoading(size: IfeeSize.medium),
              const SizedBox(height: 6),
              Text(context.tr('fridge_searching')),
            ]),
          );
        }
        final all = snap.data ?? const <FridgeMatch>[];
        bool unsafe(FridgeMatch m) {
          if (allergy.isEmpty) return false;
          final h = AllergyChecker.recipeHits(m.recipe, allergy);
          return h.definite.isNotEmpty || (allergy.strict && h.possible.isNotEmpty);
        }

        String? expiringIn(Recipe r) {
          for (final e in expiring) {
            if (r.ingredients.any((i) => covers(e.name, i.name))) return e.name;
          }
          return null;
        }

        final limit = budgetLimit(loc);
        var res = all.where((m) => !_hideUnsafe || !unsafe(m)).toList();
        final budgetRes = res.where((m) => m.recipe.ingredients.fold<double>(0, (a, i) => a + estimateCost(i, loc)) <= limit).toList();
        if (_underBudget && budgetRes.isNotEmpty) res = budgetRes;
        if (_expiringFirst && expiring.isNotEmpty) {
          res.sort((a, b) {
            final ea = expiringIn(a.recipe) != null ? 1 : 0, eb = expiringIn(b.recipe) != null ? 1 : 0;
            return ea != eb ? eb - ea : b.percent.compareTo(a.percent);
          });
        }
        if (res.isEmpty) res = all; // filters never empty the page
        return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Text(context.tr(_relaxed ? 'ftp_closest' : 'ftp_you_can_cook', {'n': res.length}), style: Ds.serif(26)),
          if (_relaxed) Text(context.tr('ftp_closest_sub'), style: const TextStyle(color: Ds.grey)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (expiring.isNotEmpty)
              FilterChip(label: Text(context.tr('ftp_use_expiring')), selected: _expiringFirst, onSelected: (v) => setState(() => _expiringFirst = v)),
            FilterChip(
              label: Text(context.tr('ftp_under', {'price': formatMoney(limit, loc)})),
              selected: _underBudget,
              onSelected: (v) => setState(() => _underBudget = v),
            ),
            if (!allergy.isEmpty) FilterChip(label: Text(context.tr('hide_unsafe_for_me')), selected: _hideUnsafe, onSelected: (v) => setState(() => _hideUnsafe = v)),
          ]),
          if (_underBudget && budgetRes.isEmpty)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(context.tr('ftp_none_under', {'price': formatMoney(limit, loc)}), style: const TextStyle(color: Ds.grey))),
          const SizedBox(height: 12),
          for (final m in res.take(60)) _FridgeResultCard(match: m, expiring: expiringIn(m.recipe), unsafe: unsafe(m), location: loc),
          if (res.length > 60) Text(context.tr('fridge_more', {'n': res.length - 60}), textAlign: TextAlign.center),
        ]);
      },
    );
  }
}

class _BigAction extends StatelessWidget {
  const _BigAction({required this.icon, required this.label, required this.onTap, this.dark = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool dark;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 58,
        child: dark
            ? FilledButton.icon(onPressed: onTap, icon: Icon(icon), label: Text(label, style: const TextStyle(fontSize: 16)))
            : OutlinedButton.icon(onPressed: onTap, icon: Icon(icon), label: Text(label, style: const TextStyle(fontSize: 16))),
      );
}

/// "100% — You have everything" / "85% — Missing 1 item".
String matchBadgeText(BuildContext context, int percent, int missing) => missing == 0
    ? context.tr('ftp_badge_all', {'p': percent})
    : context.tr(missing == 1 ? 'ftp_badge_missing_1' : 'ftp_badge_missing_n', {'p': percent, 'n': missing});

class _FridgeResultCard extends StatelessWidget {
  const _FridgeResultCard({required this.match, required this.expiring, required this.unsafe, required this.location});
  final FridgeMatch match;
  final String? expiring;
  final bool unsafe;
  final String location;

  @override
  Widget build(BuildContext context) {
    final r = match.recipe;
    final country = context.read<ContentProvider>().country(r.countryId);
    final inv = context.read<PantryInventoryProvider>();
    final color = match.missing.isEmpty ? const Color(0xFF2E7D32) : (match.missing.length == 1 ? const Color(0xFF5E9E3A) : const Color(0xFFB7791F));
    final exp = expiring == null ? null : inv.items.where((i) => i.name == expiring).firstOrNull?.daysLeft(DateTime.now());
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Ds.rCard)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openRecipe(context, r),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (expiring != null)
            Container(
              color: const Color(0xFFFFE9D6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text('⏰ ${context.tr(exp != null && exp <= 0 ? 'ftp_cook_today_now' : 'ftp_cook_today', {'x': expiring!.toLowerCase()})}',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: Ds.ink)),
            ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                FoodImage(recipe: r, width: 76, height: 76, radius: 16, emojiSize: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.localizedTitle(context.lang), style: Ds.serif(19)),
                    const SizedBox(height: 2),
                    Text('${country?.localizedName(context.lang) ?? ''} · ${timeLabel(context, r.totalMin)}', style: const TextStyle(color: Ds.grey, fontSize: 13)),
                    const SizedBox(height: 6),
                    if (match.percent > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Ds.rPill)),
                        child: Text(matchBadgeText(context, match.percent, match.missing.length),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
                      ),
                  ]),
                ),
              ]),
              if (unsafe)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('❌ ${context.tr('not_safe_label')}', style: const TextStyle(color: Ds.red, fontWeight: FontWeight.w700)),
                ),
              for (final (have, instead) in match.viaSwap)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('🔁 ${context.tr('fridge_using_swap', {'have': have, 'instead': instead})}', style: const TextStyle(fontSize: 13)),
                ),
              if (match.missing.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(context.tr('fridge_missing'), style: const TextStyle(fontWeight: FontWeight.w700)),
                for (final m in match.missing.take(8))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '• ${m.ingredient.localizedName(context.lang)}', style: const TextStyle(color: Ds.red, fontWeight: FontWeight.w600)),
                      if (m.swap != null)
                        TextSpan(
                          text: '  → ${context.tr('fridge_swap_line', {'swap': m.swap!.swapName, 'shop': m.swap!.shop, 'price': formatMoney(m.swap!.price, location)})}',
                          style: const TextStyle(color: Ds.grey, fontSize: 13),
                        ),
                    ])),
                  ),
                if (match.missing.length > 8) Text('+ ${match.missing.length - 8}', style: const TextStyle(color: Ds.grey)),
              ],
              const SizedBox(height: 12),
              Row(children: [
                if (match.missing.isNotEmpty)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => addMissingToList(context, r, [for (final m in match.missing) m.ingredient]),
                      child: Text(context.tr('ftp_add_missing'), textAlign: TextAlign.center),
                    ),
                  ),
                if (match.missing.isNotEmpty) const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      context.read<LibraryProvider>().addSaving(location, match.savedCost);
                      startCooking(context, r);
                    },
                    child: Text(context.tr('cook_now')),
                  ),
                ),
              ]),
              if (match.missing.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => StoreSearchScreen(initialIngredient: match.missing.first.ingredient.name))),
                    icon: const Icon(Icons.storefront_rounded, size: 18),
                    label: Text(context.tr('ftp_where_buy', {'x': match.missing.first.ingredient.name})),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Adds missing ingredients to the grocery list (no duplicates) and says how many were new.
void addMissingToList(BuildContext context, Recipe r, List<Ingredient> missing) {
  final n = context.read<PlannerProvider>().addExtras(
    [for (final i in missing) (i.name, i.amount, i.unit)],
    from: r.localizedTitle(context.lang),
  );
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(n == 0 ? context.tr('ftp_already_on_list') : context.tr('ftp_added_n', {'n': n})),
  ));
}

/// Recipe Detail banner: "You have 6, you need 2" + [Add Missing to Shopping List].
class FridgeBanner extends StatelessWidget {
  const FridgeBanner({super.key, required this.recipe});
  final Recipe recipe;
  @override
  Widget build(BuildContext context) {
    final inv = context.watch<PantryInventoryProvider>();
    if (inv.items.isEmpty || recipe.isDrink) return const SizedBox.shrink();
    final needed = recipe.ingredients.where((i) => !i.optional && !isStaple(i)).toList();
    final have = needed.where((i) => inv.items.any((x) => covers(x.name, i.name))).toList();
    final missing = needed.where((i) => !have.contains(i)).toList();
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: missing.isEmpty ? Ds.mint : Ds.butter, borderRadius: BorderRadius.circular(Ds.rCard)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          missing.isEmpty ? context.tr('ftp_banner_all') : context.tr('ftp_banner', {'x': have.length, 'y': missing.length}),
          style: Ds.serif(18),
        ),
        if (missing.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(missing.map((i) => i.localizedName(context.lang)).join(', '), style: const TextStyle(color: Ds.red, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => addMissingToList(context, recipe, missing),
            icon: const Icon(Icons.add_shopping_cart_rounded),
            label: Text(context.tr('ftp_add_missing')),
          ),
        ],
      ]),
    );
  }
}
