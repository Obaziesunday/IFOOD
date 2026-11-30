import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../widgets/ifee_icon.dart';
import '../core/design.dart';
import '../core/l10n.dart';
import '../core/units.dart';
import '../services/allergy_checker.dart';
import '../services/fridge_matcher.dart';
import '../state/allergy_provider.dart';
import '../services/vision_service.dart';
import '../services/shopping_service.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/settings_provider.dart';
import '../widgets/food_image.dart';
import '../widgets/recipe_card.dart';
import 'cook_mode_screen.dart';

/// Fridge To Feast: tick what you have (or snap your fridge) → recipes with a 70%+ match.
class FridgeScreen extends StatefulWidget {
  const FridgeScreen({super.key});
  @override
  State<FridgeScreen> createState() => _FridgeScreenState();
}

class _FridgeScreenState extends State<FridgeScreen> {
  late Set<String> _have;
  bool _usePantry = true;
  final _add = TextEditingController();
  Future<List<FridgeMatch>>? _results;
  Set<String> _searched = const {};
  bool _detecting = false;
  bool _manualFallback = false;
  Uint8List? _photo;

  /// AI suggestions from the photo, awaiting the user's confirm / delete.
  List<DetectedIngredient> _detected = const [];
  final Set<String> _keep = {};
  bool _hideUnsafe = false;

  @override
  void initState() {
    super.initState();
    _have = {...context.read<LibraryProvider>().fridge};
  }

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  void _toggle(String i) {
    setState(() => _have.contains(i) ? _have.remove(i) : _have.add(i));
    context.read<LibraryProvider>().setFridge(_have);
  }

  Future<void> _takePhoto() async {
    final vision = context.read<VisionService>();
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1024, imageQuality: 85);
      if (x == null || !mounted) return;
      final bytes = await x.readAsBytes();
      setState(() {
        _photo = bytes;
        _detecting = true;
        _manualFallback = false;
        _detected = const [];
      });
      final found = await vision.detectIngredients(bytes);
      if (!mounted) return;
      setState(() {
        _detecting = false;
        if (found == null) {
          _manualFallback = true;
        } else {
          _detected = found.where((d) => !_have.contains(d.name)).toList();
          _keep
            ..clear()
            ..addAll(_detected.where((d) => d.confidence >= 0.5).map((d) => d.name));
          _manualFallback = _detected.isEmpty;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _detecting = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('camera_unavailable'))));
      }
    }
  }

  void _confirmDetected() {
    setState(() {
      _have.addAll(_keep);
      _detected = const [];
      _keep.clear();
    });
    context.read<LibraryProvider>().setFridge(_have);
  }

  void _find() {
    final content = context.read<ContentProvider>();
    final lib = context.read<LibraryProvider>();
    final loc = priceLocation(context.read<SettingsProvider>().location);
    final have = {..._have};
    if (_usePantry) {
      for (final k in lib.myPantry) {
        have.add(k.startsWith('name:') ? k.substring(5) : k.split('-').skip(1).join(' '));
      }
    }
    setState(() {
      _searched = {..._have};
      _results = content.allRecipes().then((all) => FridgeMatcher.match(
            recipes: all.where((r) => !r.isDrink),
            have: have,
            location: loc,
            pantryFor: content.pantryFor,
          ));
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final lib = context.watch<LibraryProvider>();
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('fridge_to_feast'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
        Row(children: [
          Expanded(child: Text(context.tr('fridge_sub'), style: t.textTheme.bodyLarge)),
          const IfeeIcon(pose: IfeePose.fridge, dimension: 110),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _detecting ? null : _takePhoto,
              icon: const Icon(Icons.photo_camera_rounded),
              label: Text(context.tr('fridge_photo')),
            ),
          ),
        ]),
        if (_photo != null) ...[
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(_photo!, width: 72, height: 72, fit: BoxFit.cover),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _detecting
                  ? Row(children: [
                      const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 10),
                      Expanded(child: Text(context.tr('fridge_detecting'))),
                    ])
                  : Text(
                      context.tr(_manualFallback
                          ? 'fridge_detect_failed'
                          : (_detected.isEmpty ? 'fridge_detect_added' : 'fridge_detect_review')),
                      style: t.textTheme.bodyMedium,
                    ),
            ),
          ]),
        ],
        if (_detected.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(context.tr('fridge_detected_title', {'n': _detected.length}), style: t.textTheme.titleSmall),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in _detected)
              InputChip(
                avatar: Icon(_keep.contains(d.name) ? Icons.check_circle_rounded : Icons.radio_button_unchecked, size: 18),
                label: Text('${d.name} · ${(d.confidence * 100).round()}%'),
                selected: _keep.contains(d.name),
                onPressed: () => setState(() => _keep.contains(d.name) ? _keep.remove(d.name) : _keep.add(d.name)),
                onDeleted: () => setState(() {
                  _detected = _detected.where((x) => x.name != d.name).toList();
                  _keep.remove(d.name);
                }),
                deleteButtonTooltipMessage: context.tr('remove'),
              ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _keep.isEmpty ? null : _confirmDetected,
                icon: const Icon(Icons.done_all_rounded),
                label: Text(context.tr('fridge_confirm_n', {'n': _keep.length})),
              ),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              context.tr(context.read<VisionService>().lastSource == VisionSource.cloud ? 'fridge_ai_cloud' : 'fridge_ai_device'),
              style: t.textTheme.bodySmall,
            ),
          ),
        ],
        const SizedBox(height: 14),
        TextField(
          controller: _add,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) {
            final s = v.trim();
            if (s.isEmpty) return;
            _toggle(s[0].toUpperCase() + s.substring(1));
            _add.clear();
          },
          decoration: InputDecoration(prefixIcon: const Icon(Icons.add_rounded), hintText: context.tr('fridge_add_hint')),
        ),
        if (_have.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(context.tr('fridge_you_have', {'n': _have.length}), style: t.textTheme.titleSmall),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final h in _have)
              InputChip(label: Text(h), selected: true, onDeleted: () => _toggle(h), onPressed: () => _toggle(h)),
          ]),
        ],
        for (final g in kFridgeGroups.entries) ...[
          const SizedBox(height: 14),
          Text(context.tr(g.key), style: t.textTheme.titleSmall),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final i in g.value)
              if (!_have.contains(i)) FilterChip(label: Text(i), selected: false, onSelected: (_) => _toggle(i)),
          ]),
        ],
        if (lib.myPantry.isNotEmpty)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _usePantry,
            onChanged: (v) => setState(() => _usePantry = v),
            title: Text(context.tr('fridge_include_pantry', {'n': lib.myPantry.length})),
          ),
        const SizedBox(height: 12),
        Text(context.tr('fridge_staples_note'), style: t.textTheme.bodySmall),
        const SizedBox(height: 10),
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            onPressed: _have.isEmpty ? null : _find,
            icon: const Icon(Icons.auto_awesome_rounded),
            label: Text(context.tr('fridge_find')),
          ),
        ),
        if (_results != null)
          FutureBuilder<List<FridgeMatch>>(
            future: _results,
            builder: (ctx, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(children: [
                    const IfeeLoading(size: IfeeSize.medium),
                    const SizedBox(height: 6),
                    Text(context.tr('fridge_searching')),
                  ]),
                );
              }
              final allergy = context.watch<AllergyProvider>().profile;
              final hits = {
                for (final m in snap.data ?? const <FridgeMatch>[])
                  m.recipe.id: allergy.isEmpty ? null : AllergyChecker.recipeHits(m.recipe, allergy),
              };
              bool unsafe(FridgeMatch m) {
                final h = hits[m.recipe.id];
                return h != null && (h.definite.isNotEmpty || (allergy.strict && h.possible.isNotEmpty));
              }
              final res = (snap.data ?? const <FridgeMatch>[]).where((m) => !_hideUnsafe || !unsafe(m)).toList();
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SizedBox(height: 22),
                Text(context.tr('fridge_results', {'n': res.length}), style: t.textTheme.titleLarge),
                if (!allergy.isEmpty)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.health_and_safety_outlined, color: Ds.blue),
                    title: Text(context.tr('hide_unsafe_for_me')),
                    value: _hideUnsafe,
                    onChanged: (v) => setState(() => _hideUnsafe = v),
                  ),
                const SizedBox(height: 10),
                if (res.isEmpty)
                  SoftCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(children: [
                      const IfeeIcon(pose: IfeePose.waving, size: IfeeSize.medium),
                      Text(context.tr('fridge_none'), textAlign: TextAlign.center, style: t.textTheme.bodyLarge),
                    ]),
                  ),
                if (res.isNotEmpty) ...[
                  Text(context.tr('fridge_top_3'), style: t.textTheme.titleMedium),
                  const SizedBox(height: 8),
                ],
                for (final m in res.take(3)) _MatchCard(match: m, hits: hits[m.recipe.id], have: _searched),
                if (res.length > 3)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(context.tr('fridge_more_matches', {'n': res.length - 3}), style: t.textTheme.titleSmall),
                    children: [
                      for (final m in res.skip(3).take(57)) _MatchCard(match: m, hits: hits[m.recipe.id], have: _searched),
                      if (res.length > 60) Text(context.tr('fridge_more', {'n': res.length - 60}), textAlign: TextAlign.center),
                    ],
                  ),
              ]);
            },
          ),
      ]),
    );
  }
}

class _MatchCard extends StatelessWidget {
  const _MatchCard({required this.match, this.hits, this.have = const {}});
  final FridgeMatch match;

  /// What the user put in (to show "Uses 8/10 of your ingredients").
  final Set<String> have;

  /// The user's allergens in this recipe (null = no allergies saved).
  final ({Set<String> definite, Set<String> possible})? hits;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final r = match.recipe;
    final loc = priceLocation(context.read<SettingsProvider>().location);
    final country = context.read<ContentProvider>().country(r.countryId);
    final color = match.percent >= 100
        ? const Color(0xFF2E7D32)
        : (match.percent >= 85 ? const Color(0xFF5E9E3A) : const Color(0xFFE09B1A));
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => openRecipe(context, r),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              FoodImage(recipe: r, width: 64, height: 64, radius: 14, emojiSize: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.localizedTitle(context.lang), style: t.textTheme.titleSmall),
                  Text('${country?.flagEmoji ?? ''} ${country?.localizedName(context.lang) ?? ''} · ${timeLabel(context, r.totalMin)}',
                      style: t.textTheme.bodySmall),
                  if (have.isNotEmpty)
                    Text(
                      context.tr('fridge_uses_x_of_y', {
                        'x': have.where((h) => r.ingredients.any((i) => covers(h, i.name))).length,
                        'y': have.length,
                      }),
                      style: t.textTheme.bodySmall?.copyWith(color: Ds.blue, fontWeight: FontWeight.w700),
                    ),
                  Text(context.tr('fridge_have_x_of_y', {'x': match.matched, 'y': match.total}), style: t.textTheme.bodySmall),
                ]),
              ),
              SizedBox(
                width: 58,
                height: 58,
                child: Stack(alignment: Alignment.center, children: [
                  CircularProgressIndicator(value: match.percent / 100, strokeWidth: 6, color: color, backgroundColor: color.withValues(alpha: 0.15)),
                  Text('${match.percent}%', style: t.textTheme.labelLarge?.copyWith(color: color, fontWeight: FontWeight.w800)),
                ]),
              ),
            ]),
            if (hits != null && hits!.definite.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: const Color(0xFFEF4444), borderRadius: BorderRadius.circular(10)),
                child: Text('❌ ${context.tr('not_safe_for_you', {'list': hits!.definite.map((k) => k.startsWith('custom:') ? k.substring(7) : context.tr(k)).join(', ')})}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              )
            else if (hits != null && hits!.possible.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('⚠️ ${context.tr('may_contain_list', {'list': hits!.possible.map((k) => k.startsWith('custom:') ? k.substring(7) : context.tr(k)).join(', ')})}',
                    style: t.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
              ),
            if (match.noShopping)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: const Color(0xFF2E7D32), borderRadius: BorderRadius.circular(10)),
                child: Text('✅ ${context.tr('cook_now_no_shopping')}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              ),
            for (final (have, instead) in match.viaSwap)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('🔁 ${context.tr('fridge_using_swap', {'have': have, 'instead': instead})}', style: t.textTheme.bodySmall),
              ),
            if (match.missing.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(context.tr('fridge_missing'), style: t.textTheme.labelLarge),
              for (final m in match.missing)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    m.swap == null
                        ? '• ${m.ingredient.localizedName(context.lang)}'
                        : '• ${m.ingredient.localizedName(context.lang)} → ${context.tr('fridge_swap_line', {
                            'swap': m.swap!.swapName,
                            'shop': m.swap!.shop,
                            'price': formatMoney(m.swap!.price, loc),
                          })}',
                    style: t.textTheme.bodyMedium,
                  ),
                ),
            ],
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                onPressed: () {
                  context.read<LibraryProvider>().addSaving(loc, match.savedCost);
                  startCooking(context, r);
                },
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(context.tr('cook_now')),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
