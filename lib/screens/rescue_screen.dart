import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../widgets/ifee_icon.dart';
import '../core/l10n.dart';
import '../models/recipe.dart';
import 'package:flutter/foundation.dart' show Uint8List;

import '../models/allergy.dart';
import '../services/allergen_rules.dart';
import '../services/vision_service.dart';
import '../state/allergy_provider.dart';
import '../state/cook_session_provider.dart';
import '../state/library_provider.dart';

/// Problem → which fix variants exist (first is the default).
const kRescueProblems = <String, (String emoji, List<String> variants, String canSave)>{
  'salty': ('🧂', ['sauce', 'rice', 'dry'], 'usually'),
  'spicy': ('🌶️', ['sauce', 'rice', 'dry'], 'yes'),
  'watery': ('💧', ['sauce', 'rice'], 'yes'),
  'thick': ('🥣', ['sauce'], 'yes'),
  'burnt': ('🔥', ['sauce', 'rice', 'dry'], 'usually'),
  'bland': ('😐', ['sauce', 'dry'], 'yes'),
  'rice_hard': ('🍚', ['rice'], 'yes'),
  'dry': ('🏜️', ['sauce', 'rice', 'dry'], 'yes'),
};

/// Picks the fix variant that matches the dish: rice dishes, saucy dishes, or dry/grilled food.
String rescueVariant(String problem, Recipe? r) {
  final variants = kRescueProblems[problem]!.$2;
  String want = 'sauce';
  if (r != null) {
    if (r.category == 'rice' || r.tags.contains('rice')) {
      want = 'rice';
    } else if (r.tags.any((t) => t == 'grill' || t == 'fried' || t == 'baked') ||
        {'snack', 'street', 'bread', 'side'}.contains(r.category)) {
      want = 'dry';
    }
  }
  return variants.contains(want) ? want : variants.first;
}

/// Maps a photo of the pot to a likely problem (best guess, user confirms).
String? guessProblem(Map<String, double> m) {
  if (m.isEmpty) return null;
  final l = m['lightness']!, s = m['saturation']!, glare = m['glare']!;
  if (l < 0.2) return 'burnt';
  if (glare > 0.18 || (l > 0.65 && s < 0.25)) return 'watery';
  if (m['contrast']! > 0.3 && l < 0.35) return 'dry';
  if (s < 0.15) return 'bland';
  return null;
}

/// Rescue My Dish: pick the problem (or photograph the pot) → can it be saved,
/// a 3-step fix with amounts and time, what it should look like, Back to Cooking.
class RescueScreen extends StatefulWidget {
  const RescueScreen({super.key, this.recipe, this.fromCookMode = false});
  final Recipe? recipe;
  final bool fromCookMode;

  @override
  State<RescueScreen> createState() => _RescueScreenState();
}

class _RescueScreenState extends State<RescueScreen> {
  String? _problem;
  bool _guessed = false;
  bool _counted = false;

  // Photo diagnosis: ranked guesses, the one being shown, and whether the user confirmed it.
  List<PotDiagnosis> _guesses = const [];
  int _guessIndex = 0;
  bool _confirmed = false;
  bool _diagnosing = false;
  Uint8List? _photoBytes;

  Future<void> _photo() async {
    final vision = context.read<VisionService>();
    final recipe = widget.recipe ?? context.read<CookSessionProvider>().recipe;
    final lang = context.lang;
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1024, imageQuality: 85);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (!mounted) return;
      setState(() {
        _photoBytes = bytes;
        _diagnosing = true;
        _guesses = const [];
      });
      final g = await vision.diagnosePot(bytes, recipe: recipe, lang: lang);
      if (!mounted) return;
      setState(() {
        _diagnosing = false;
        _guesses = g;
        _guessIndex = 0;
        _confirmed = false;
        _problem = g.isEmpty ? null : g.first.problem;
        _guessed = g.isNotEmpty;
      });
      if (g.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('rescue_photo_unsure'))));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('camera_unavailable'))));
      }
    }
  }

  Widget _diagnosisCard(BuildContext context, PotDiagnosis d) {
    final t = Theme.of(context);
    final pct = (d.confidence * 100).round();
    final evidence = [
      ...d.evidence,
      for (final (k, args) in d.evidenceKeys) context.tr(k, args),
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: t.colorScheme.primary.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (_photoBytes != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(_photoBytes!, width: 56, height: 56, fit: BoxFit.cover),
              ),
            if (_photoBytes != null) const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  context.tr(_guessIndex == 0 ? 'rescue_best_guess' : 'rescue_next_guess', {'n': _guessIndex + 1}),
                  style: t.textTheme.labelLarge,
                ),
                Text(context.tr('rescue_p_${d.problem}'), style: t.textTheme.titleLarge),
              ]),
            ),
            Column(children: [
              Text('$pct%', style: t.textTheme.titleLarge?.copyWith(color: t.colorScheme.primary)),
              Text(context.tr('confidence'), style: t.textTheme.labelSmall),
            ]),
          ]),
          if (evidence.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(context.tr('rescue_evidence'), style: t.textTheme.labelLarge),
            for (final e in evidence)
              Padding(padding: const EdgeInsets.only(top: 3), child: Text('• $e', style: t.textTheme.bodyMedium)),
          ],
          if (_confirmed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('✅ ${context.tr('rescue_confirmed')}', style: t.textTheme.bodyMedium),
            ),
        ]),
      ),
    );
  }

  void _finish() {
    if (_problem != null && !_counted) {
      _counted = true;
      context.read<LibraryProvider>().addRescue();
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final session = context.watch<CookSessionProvider>();
    final p = _problem;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('rescue_my_dish'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
        if (widget.recipe != null)
          Text(context.tr('rescue_for', {'dish': widget.recipe!.localizedTitle(context.lang)}), style: t.textTheme.bodyMedium),
        Row(children: [
          Expanded(child: Text(context.tr('rescue_whats_wrong'), style: t.textTheme.headlineSmall)),
          const IfeeIcon(pose: IfeePose.rescue, dimension: 104),
        ]),
        const SizedBox(height: 14),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.6,
          children: [
            for (final e in kRescueProblems.entries)
              Material(
                color: p == e.key ? t.colorScheme.primary : t.colorScheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => setState(() {
                    _problem = e.key;
                    _guessed = false;
                    _guesses = const [];
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(children: [
                      Text(e.value.$1, style: const TextStyle(fontSize: 24)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.tr('rescue_p_${e.key}'),
                          style: t.textTheme.titleSmall?.copyWith(color: p == e.key ? t.colorScheme.onPrimary : null),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _photo,
          icon: const Icon(Icons.photo_camera_rounded),
          label: Text(context.tr('rescue_photo')),
        ),
        if (_diagnosing)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(children: [
              const IfeeLoading(dimension: 64),
              const SizedBox(width: 12),
              Expanded(child: Text(context.tr('rescue_diagnosing'))),
            ]),
          ),
        if (p != null) ...[
          const SizedBox(height: 20),
          if (_guessed && _guesses.isNotEmpty) _diagnosisCard(context, _guesses[_guessIndex]),
          _FixCard(problem: p, variant: rescueVariant(p, widget.recipe ?? session.recipe), recipe: widget.recipe ?? session.recipe),
          if (_guessed && _guesses.isNotEmpty && !_confirmed) ...[
            const SizedBox(height: 12),
            Text(context.tr('rescue_is_this_right'), style: t.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => setState(() => _confirmed = true),
                  icon: const Icon(Icons.check_rounded),
                  label: Text(context.tr('yes')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => setState(() {
                    if (_guessIndex + 1 < _guesses.length) {
                      _guessIndex++;
                      _problem = _guesses[_guessIndex].problem;
                    } else {
                      _guesses = const [];
                      _guessed = false;
                      _problem = null;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('rescue_out_of_guesses'))));
                    }
                  }),
                  icon: const Icon(Icons.close_rounded),
                  label: Text(context.tr('no_next_fix')),
                ),
              ),
            ]),
          ],
        ],
        const SizedBox(height: 20),
        if (widget.fromCookMode || session.active)
          SizedBox(
            height: 56,
            child: FilledButton.icon(
              onPressed: _finish,
              icon: const Icon(Icons.soup_kitchen_rounded),
              label: Text(context.tr('back_to_cooking')),
            ),
          )
        else
          FilledButton(onPressed: _finish, child: Text(context.tr(p == null ? 'close' : 'rescue_fixed_it'))),
        if (session.active && session.currentTimer != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              context.tr('rescue_timer_running', {'n': session.stepIndex + 1}),
              textAlign: TextAlign.center,
              style: t.textTheme.bodySmall,
            ),
          ),
      ]),
    );
  }
}

/// "This fix contains Dairy — unsafe for you. Here is a safe alternative: …"
List<Widget> _allergyWarnings(BuildContext context, List<String> steps) {
  final profile = context.watch<AllergyProvider>().profile;
  if (profile.isEmpty) return const [];
  final out = <Widget>[];
  final seen = <Allergen>{};
  for (final s in steps) {
    final (contains, _) = allergensOf(s);
    for (final a in contains.intersection(profile.allergens)) {
      if (!seen.add(a)) continue;
      out.add(Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(14),
          border: Border(left: const BorderSide(color: Color(0xFFEF4444), width: 5), top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
        ),
        child: Text(
          '⚠️ ${context.tr('fix_contains_allergen', {'allergen': context.tr(a.l10nKey), 'swap': context.tr(swapFor(s, a))})}',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
      ));
    }
  }
  return out;
}

class _FixCard extends StatelessWidget {
  const _FixCard({required this.problem, required this.variant, this.recipe});
  final String problem;
  final String variant;
  final Recipe? recipe;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final save = kRescueProblems[problem]!.$3;
    final color = save == 'yes' ? const Color(0xFF2E7D32) : const Color(0xFFE09B1A);
    String step(int i) {
      final k = 'rescue_${problem}_${variant}_$i';
      final v = context.tr(k);
      return v == k ? context.tr('rescue_${problem}_$i') : v;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr('rescue_what_went_wrong'), style: t.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(context.tr('rescue_why_$problem'), style: t.textTheme.bodyLarge),
          const Divider(height: 28),
          Text(context.tr('rescue_save_or_start'), style: t.textTheme.labelLarge),
          const SizedBox(height: 4),
          Row(children: [
            Icon(save == 'yes' ? Icons.check_circle_rounded : Icons.info_rounded, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(context.tr('rescue_save_$problem'),
                  style: t.textTheme.titleMedium?.copyWith(color: color)),
            ),
          ]),
          const Divider(height: 28),
          Text(context.tr('rescue_fix_3_steps'), style: t.textTheme.titleMedium),
          const SizedBox(height: 10),
          for (var i = 1; i <= 3; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: t.colorScheme.primary,
                  child: Text('$i', style: TextStyle(color: t.colorScheme.onPrimary, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(step(i), style: t.textTheme.bodyLarge)),
              ]),
            ),
          ..._allergyWarnings(context, [for (var i = 1; i <= 3; i++) step(i)]),
          Row(children: [
            const Icon(Icons.timer_outlined, size: 18),
            const SizedBox(width: 6),
            Text(context.tr('rescue_time_$problem'), style: t.textTheme.titleSmall),
          ]),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: t.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(14)),
            child: Text('👀 ${context.tr('rescue_look_$problem')}', style: t.textTheme.bodyMedium),
          ),
          const SizedBox(height: 16),
          Text(context.tr('rescue_save_or_start'), style: t.textTheme.titleMedium),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('rescue_saving_it'))));
                  Navigator.of(context).maybePop();
                },
                icon: const Icon(Icons.healing_rounded),
                label: Text(context.tr('rescue_save_it')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  final r = recipe;
                  if (r == null) {
                    Navigator.of(context).maybePop();
                    return;
                  }
                  final session = context.read<CookSessionProvider>();
                  session.start(r, chef: session.chefMode);
                  Navigator.of(context).maybePop();
                },
                icon: const Icon(Icons.restart_alt_rounded),
                label: Text(context.tr('rescue_start_again')),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
