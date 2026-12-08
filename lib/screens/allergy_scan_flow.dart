import 'dart:async';

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/allergy.dart';
import '../models/recipe.dart';
import '../services/allergen_rules.dart';
import '../services/allergy_checker.dart';
import '../services/allergy_scan_service.dart';
import '../state/content_provider.dart';
import '../widgets/scan_loader.dart';

const kSafe = Color(0xFF22C55E);
const kCareful = Color(0xFFF59E0B);
const kUnsafe = Color(0xFFEF4444);

enum _Step { start, askName, ingredients, result }

/// Check My Allergies. Two equal ways in — SCAN PHOTO or TYPE FOOD NAME. Nobody needs to
/// know the ingredients.
///
/// • Type name → ingredients straight from IFOOD's dish database (or written once by the AI
///   and saved) → tap to remove wrong ones → allergy check.
/// • Scan photo → the fast AI names the dish. ≥90% sure → ingredients; otherwise it asks
///   "What is this food called?" (type, speak or tap a suggestion) → the name path.
/// Allergies are always checked from the INGREDIENTS, never from the photo.
class AllergyScanFlow extends StatefulWidget {
  const AllergyScanFlow({super.key, required this.profile, this.recipe, this.onChecked});
  final AllergyProfile profile;

  /// From a recipe page: its real ingredient list, no scan needed.
  final Recipe? recipe;
  final VoidCallback? onChecked;

  @override
  State<AllergyScanFlow> createState() => _AllergyScanFlowState();
}

class _AllergyScanFlowState extends State<AllergyScanFlow> {
  late final AllergyScanService _svc;
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  final _stt = SpeechToText();
  final _loader = ScanLoader();
  bool _listening = false;

  _Step _step = _Step.start;
  Uint8List? _photo;
  FirstScan? _first;
  IdentifiedDish? _dish;
  List<ScanIngredient> _kept = [];
  final List<ScanIngredient> _removed = [];
  AllergyResult? _result;
  AllergyScanLog _log = AllergyScanLog();

  /// Bumped by Cancel / a new scan so a late answer is ignored.
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _svc = AllergyScanService(allRecipes: context.read<ContentProvider>().allRecipes);
    SharedPreferences.getInstance().then((p) => _svc.prefs = p);
    if (widget.recipe != null) {
      _dish = _svc.fromRecipe(widget.recipe!);
      _kept = [..._dish!.ingredients];
      _step = _Step.ingredients;
      _log.save({'user_provided_name': widget.recipe!.title, 'final_dish': _dish!.dish, 'stage2_confidence': 100, 'source': 'recipe'});
    }
  }

  @override
  void dispose() {
    _loader.cancel();
    if (!_log.finished && _log.started) _log.save({'result': 'cancelled'});
    _name.dispose();
    _nameFocus.dispose();
    if (_listening) _stt.stop();
    super.dispose();
  }

  // ------------------------------------------------------------------ actions
  void _newLog() {
    if (!_log.finished && _log.started) _log.save({'result': 'cancelled'});
    _log = AllergyScanLog();
  }

  void _reset() {
    _newLog();
    _run++;
    setState(() {
      _photo = null;
      _first = null;
      _dish = null;
      _kept = [];
      _removed.clear();
      _result = null;
      _name.clear();
      _step = _Step.start;
    });
  }

  void _cancelled() {
    _run++;
    _log.save({'result': 'cancelled'});
    _log.finished = true;
  }

  Future<void> _scanPhoto(ImageSource src) async {
    if (_listening) _stt.stop();
    Uint8List? bytes;
    try {
      // Resized on the device before anything is sent: max 1024 px, JPEG 70%.
      final x = await ImagePicker().pickImage(source: src, maxWidth: 1024, maxHeight: 1024, imageQuality: 70);
      if (x == null) return;
      bytes = await x.readAsBytes();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('camera_unavailable'))));
      return;
    }
    if (!mounted) return;
    final run = ++_run;
    _newLog();
    _loader.show(context, photo: bytes, firstStep: 0, waitStep: 2, onCancel: _cancelled);
    final small = await AllergyScanService.shrink(bytes);
    setState(() {
      _photo = small;
      _first = null;
      _dish = null;
      _result = null;
      _name.clear();
    });
    unawaited(_log.photo(small));
    final s = await _svc.scanPhoto(small);
    if (!mounted || run != _run) return;
    _first = s;
    unawaited(_log.save({
      'stage1_guess': s.dishGuess,
      'stage1_confidence': s.confidence,
      'stage1_clues': {'clues': s.clues},
      'stage1_alternatives': s.alternatives,
      'source': s.fromAi ? 'ai' : 'none',
    }));
    if (s.sure) {
      _identified(_svc.fromPhoto(s));
    } else {
      // Not sure (or the AI is off / too slow): ask for the name straight away.
      setState(() => _step = _Step.askName);
      WidgetsBinding.instance.addPostFrameCallback((_) => _nameFocus.requestFocus());
    }
    await _loader.finish(lastStep: 2);
  }

  void _typeName() {
    if (_listening) _stt.stop();
    _run++;
    _newLog();
    setState(() {
      _listening = false;
      _photo = null;
      _first = null;
      _dish = null;
      _result = null;
      _step = _Step.askName;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _nameFocus.requestFocus());
  }

  Future<void> _findByName([String? name]) async {
    final n = (name ?? _name.text).trim();
    if (n.isEmpty) {
      _nameFocus.requestFocus();
      return;
    }
    _name.text = n;
    if (_listening) _stt.stop();
    FocusScope.of(context).unfocus();
    final run = ++_run;
    setState(() => _listening = false);
    _loader.show(context, photo: _photo, firstStep: 1, waitStep: 2, onCancel: _cancelled);
    unawaited(_log.save({'user_provided_name': n, if (_photo == null) 'source': 'name'}));
    final d = await _svc.byName(n, photo: _photo, first: _first);
    if (!mounted || run != _run) return;
    unawaited(_log.save({
      'stage2_confidence': d.confidence,
      'name_match': d.nameMatch,
      'visual_match': d.visualMatch,
      'ingredient_match': d.ingredientMatch,
    }));
    _identified(d);
    await _loader.finish(lastStep: 2);
  }

  void _identified(IdentifiedDish d) {
    _log.save({'final_dish': d.dish});
    setState(() {
      _dish = d;
      _kept = [...d.ingredients];
      _removed.clear();
      _step = _Step.ingredients;
    });
  }

  Future<void> _check() async {
    final run = ++_run;
    _loader.show(context, photo: _photo, firstStep: 3, waitStep: 3, onCancel: () => _run++);
    final d = _dish!;
    final r = AllergyScanService.check(d, _kept, widget.profile);
    String key(AllergyFinding f) => f.allergen?.name ?? f.custom!;
    _log.finished = true;
    unawaited(_log.save({
      'final_ingredients': [for (final i in _kept) i.name],
      'removed_ingredients': [for (final i in _removed) i.name],
      'allergens_found': {...r.danger.map(key)}.toList(),
      'possible_allergens': {...r.hidden.map(key)}.toList(),
      'result': r.danger.isNotEmpty ? 'unsafe' : (r.hidden.isNotEmpty ? 'check' : 'safe'),
    }));
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted || run != _run) return;
    widget.onChecked?.call();
    setState(() {
      _result = r;
      _step = _Step.result;
    });
    await _loader.finish(lastStep: 3);
  }

  Future<void> _mic() async {
    if (_listening) {
      await _stt.stop();
      setState(() => _listening = false);
      return;
    }
    var ok = false;
    try {
      ok = await _stt.initialize(onStatus: (s) {
        if ((s == 'done' || s == 'notListening') && mounted) setState(() => _listening = false);
      }, onError: (_) {
        if (mounted) setState(() => _listening = false);
      });
    } catch (_) {}
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('mic_unavailable'))));
      return;
    }
    setState(() => _listening = true);
    await _stt.listen(
      localeId: context.lang == 'pcm' ? 'en_NG' : null,
      onResult: (r) {
        _name.text = r.recognizedWords;
        if (r.finalResult && r.recognizedWords.trim().isNotEmpty) _findByName();
      },
    );
  }

  // ------------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_photo != null && _step != _Step.start) _photoStrip(context),
      switch (_step) {
        _Step.start => _start(context),
        _Step.askName => _askName(context),
        _Step.ingredients => _ingredients(context),
        _Step.result => _resultView(context),
      },
      if (widget.recipe == null && _step != _Step.start) ...[const SizedBox(height: 16), _actions(context)],
    ]);
  }

  /// [Scan / Retake Photo] [Type Name] — on every step after the start.
  Widget _actions(BuildContext context) {
    const pad = EdgeInsets.symmetric(horizontal: 10, vertical: 14);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(padding: pad),
            onPressed: () => _scanPhoto(ImageSource.camera),
            icon: const Icon(Icons.photo_camera_rounded, size: 20),
            label: FittedBox(fit: BoxFit.scaleDown, child: Text(context.tr(_photo == null ? 'scan_photo_btn' : 'scan_retake'))),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(padding: pad),
            onPressed: _typeName,
            icon: const Icon(Icons.keyboard_rounded, size: 20),
            label: FittedBox(fit: BoxFit.scaleDown, child: Text(context.tr('scan_type_name'))),
          ),
        ),
      ]),
      TextButton.icon(
        onPressed: () => _scanPhoto(ImageSource.gallery),
        icon: const Icon(Icons.photo_library_outlined, size: 18),
        label: Text(context.tr('scan_from_gallery')),
      ),
    ]);
  }

  Widget _photoStrip(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [
          ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(_photo!, width: 56, height: 56, fit: BoxFit.cover)),
          const SizedBox(width: 12),
          Expanded(child: Text(context.tr('scan_your_photo'), style: Theme.of(context).textTheme.titleSmall)),
        ]),
      );

  /// Two equal ways in.
  Widget _start(BuildContext context) {
    final t = Theme.of(context);
    Widget tile(IconData icon, String key, VoidCallback onTap) => Expanded(
          child: SizedBox(
            height: 150,
            child: FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.all(12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 44),
                const SizedBox(height: 10),
                Text(context.tr(key), textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(context.tr('scan_start_two'), style: t.textTheme.bodyLarge),
      const SizedBox(height: 14),
      Row(children: [
        tile(Icons.photo_camera_rounded, 'scan_photo_btn', () => _scanPhoto(ImageSource.camera)),
        const SizedBox(width: 12),
        tile(Icons.keyboard_rounded, 'scan_type_food_name', _typeName),
      ]),
      const SizedBox(height: 6),
      TextButton.icon(
        onPressed: () => _scanPhoto(ImageSource.gallery),
        icon: const Icon(Icons.photo_library_outlined, size: 18),
        label: Text(context.tr('scan_from_gallery')),
      ),
    ]);
  }

  Widget _askName(BuildContext context) {
    final t = Theme.of(context);
    final f = _first;
    final notFood = f != null && f.fromAi && !f.isFood;
    // Suggestions only come from the AI's look-alike list (never a low-confidence verdict).
    final suggestions = <String>[
      if (f != null && f.fromAi && f.isFood && f.dishGuess.isNotEmpty) f.dishGuess,
      if (f != null && f.fromAi) ...f.alternatives,
    ].fold(<String>[], (l, s) => l.any((x) => x.toLowerCase() == s.toLowerCase()) ? l : (l..add(s))).take(4).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(context.tr(_photo == null ? 'scan_type_title' : 'scan_not_sure'), style: t.textTheme.headlineSmall),
      if (notFood) Padding(padding: const EdgeInsets.only(top: 6), child: Text(context.tr('scan_not_food'), style: t.textTheme.bodyMedium)),
      if (_photo != null && (f == null || !f.fromAi))
        Padding(padding: const EdgeInsets.only(top: 6), child: Text(context.tr('scan_ai_offline'), style: t.textTheme.bodySmall)),
      const SizedBox(height: 12),
      TextField(
        controller: _name,
        focusNode: _nameFocus,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _findByName(),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.restaurant_menu_rounded),
          hintText: context.tr('scan_name_hint'),
          suffixIcon: IconButton(
            tooltip: context.tr(_listening ? 'scan_listening' : 'scan_speak'),
            onPressed: _mic,
            icon: Icon(_listening ? Icons.stop_circle_rounded : Icons.mic_rounded, color: _listening ? kUnsafe : null),
          ),
        ),
      ),
      if (_listening) Padding(padding: const EdgeInsets.only(top: 6), child: Text(context.tr('scan_listening'), style: t.textTheme.bodySmall)),
      if (suggestions.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(context.tr('scan_is_it'), style: t.textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in suggestions) ActionChip(label: Text(s), onPressed: () => _findByName(s)),
          ActionChip(avatar: const Icon(Icons.edit_rounded, size: 16), label: Text(context.tr('scan_other')), onPressed: () => _nameFocus.requestFocus()),
        ]),
      ],
      const SizedBox(height: 14),
      SizedBox(
        height: 52,
        child: FilledButton.icon(
          onPressed: () => _findByName(),
          icon: const Icon(Icons.search_rounded),
          label: Text(context.tr('scan_find_ingredients')),
        ),
      ),
    ]);
  }

  Widget _accuracy(BuildContext context, IdentifiedDish d) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: Ds.mint, borderRadius: BorderRadius.circular(Ds.rPill)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.verified_rounded, size: 18),
          const SizedBox(width: 6),
          Flexible(
            child: Text(context.tr('scan_accuracy', {'n': d.confidence, 'basis': context.tr('basis_${d.basis}')}),
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ]),
      );

  Widget _ingredients(BuildContext context) {
    final t = Theme.of(context);
    final d = _dish!;
    final mismatch = d.visualMatch != null && d.visualMatch! < 50;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(context.tr('scan_found_in', {'dish': d.dish}), style: t.textTheme.titleLarge),
      const SizedBox(height: 6),
      Align(alignment: Alignment.centerLeft, child: _accuracy(context, d)),
      if (d.matchNote.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(d.matchNote, style: t.textTheme.bodyMedium)),
      if (mismatch) Padding(padding: const EdgeInsets.only(top: 8), child: Text(context.tr('scan_photo_mismatch', {'dish': d.dish}), style: t.textTheme.bodyMedium?.copyWith(color: kCareful))),
      if (!d.fromDatabase && !d.fromAi) Padding(padding: const EdgeInsets.only(top: 8), child: Text(context.tr('scan_from_name_only'), style: t.textTheme.bodySmall)),
      const SizedBox(height: 12),
      Text(context.tr('scan_tap_remove'), style: t.textTheme.bodyMedium?.copyWith(color: Ds.grey)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final i in _kept)
          InputChip(
            avatar: i.visible ? Icon(Icons.visibility_rounded, size: 16, semanticLabel: context.tr('scan_seen')) : null,
            label: Text(i.name),
            onDeleted: () => setState(() {
              _kept.remove(i);
              _removed.add(i);
            }),
            onPressed: () => setState(() {
              _kept.remove(i);
              _removed.add(i);
            }),
            deleteIcon: const Icon(Icons.close_rounded, size: 18),
          ),
      ]),
      if (_removed.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(context.tr('scan_removed'), style: t.textTheme.bodySmall),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final i in _removed)
            ActionChip(
              avatar: const Icon(Icons.undo_rounded, size: 16),
              label: Text(i.name, style: const TextStyle(decoration: TextDecoration.lineThrough)),
              onPressed: () => setState(() {
                _removed.remove(i);
                _kept.add(i);
              }),
            ),
        ]),
      ],
      const SizedBox(height: 16),
      if (_kept.isEmpty)
        Text(context.tr('scan_no_ingredients_left'), style: t.textTheme.bodyMedium)
      else
        SizedBox(
          height: 54,
          child: FilledButton.icon(onPressed: _check, icon: const Icon(Icons.health_and_safety_rounded), label: Text(context.tr('scan_check_btn'))),
        ),
    ]);
  }

  Widget _resultView(BuildContext context) {
    final t = Theme.of(context);
    final r = _result!;
    final d = _dish!;
    String label(AllergyFinding f) => f.allergen != null ? context.tr(f.allergen!.l10nKey) : f.custom!;
    final dangerAllergens = <String>{for (final f in r.danger) label(f)};
    final (color, title, sub) = r.danger.isNotEmpty
        ? (kUnsafe, context.tr('scan_unsafe_title'), context.tr('scan_unsafe_contains', {'list': dangerAllergens.join(', ')}))
        : r.hidden.isNotEmpty
            ? (kCareful, context.tr('scan_check_title'), context.tr('scan_check_sub'))
            : (kSafe, context.tr('scan_safe_title'), context.tr('scan_safe_sub'));
    final checked = [
      for (final a in widget.profile.allergens) context.tr(a.l10nKey),
      ...widget.profile.custom,
    ];
    // One line per ingredient + allergen.
    final seen = <String>{};
    final lines = <(Color, String)>[
      for (final f in r.danger)
        if (seen.add('d${f.ingredient.name}${label(f)}')) (kUnsafe, context.tr('scan_found_is', {'ingredient': f.ingredient.name, 'allergen': label(f).toLowerCase()})),
      for (final f in r.hidden)
        if (seen.add('h${f.ingredient.name}${label(f)}')) (kCareful, context.tr('scan_check_line', {'ingredient': f.ingredient.name, 'allergen': label(f).toLowerCase()})),
    ];
    final swaps = <String, String>{
      for (final f in [...r.danger, ...r.hidden])
        if (f.allergen != null) f.ingredient.name: context.tr(swapFor(f.ingredient.name, f.allergen!)),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Ds.rHero), boxShadow: Ds.shadow(context)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w800, fontSize: 26, color: Colors.white)),
          const SizedBox(height: 4),
          Text(sub, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(d.dish, style: const TextStyle(color: Colors.white, fontSize: 14)),
          if (widget.profile.strict && r.danger.isEmpty && r.hidden.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(context.tr('scan_strict'), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600))),
        ]),
      ),
      const SizedBox(height: 10),
      Align(alignment: Alignment.centerLeft, child: _accuracy(context, d)),
      const SizedBox(height: 12),
      for (final (c, l) in lines)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            decoration: BoxDecoration(
              color: t.colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(14),
              border: Border(left: BorderSide(color: c, width: 5)),
            ),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Text(l, style: t.textTheme.bodyLarge),
          ),
        ),
      if (checked.isNotEmpty) Text(context.tr('scan_checked_for', {'list': checked.join(', ')}), style: t.textTheme.bodyMedium),
      const SizedBox(height: 8),
      Text(context.tr('scan_ingredients_checked', {'list': _kept.map((i) => i.name).join(', ')}), style: t.textTheme.bodySmall),
      if (swaps.isNotEmpty) ...[
        const SizedBox(height: 14),
        CapsLabel(context.tr('safe_swap')),
        const SizedBox(height: 6),
        for (final e in swaps.entries) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• ${e.key} → ${e.value}', style: t.textTheme.bodyMedium)),
      ],
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _step = _Step.ingredients),
            icon: const Icon(Icons.edit_rounded),
            label: Text(context.tr('scan_edit_ingredients'), overflow: TextOverflow.ellipsis),
          ),
        ),
        if (widget.recipe == null) ...[
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(onPressed: _reset, icon: const Icon(Icons.refresh_rounded), label: Text(context.tr('scan_new'), overflow: TextOverflow.ellipsis)),
          ),
        ],
      ]),
    ]);
  }
}
