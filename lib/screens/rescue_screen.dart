import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../models/recipe.dart';
import '../services/photo_check_service.dart';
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

  Future<void> _photo() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1024, imageQuality: 80);
      if (x == null) return;
      final m = HeuristicPhotoCheckService.imageMetrics(await x.readAsBytes());
      if (!mounted) return;
      final g = guessProblem(m);
      setState(() {
        _problem = g;
        _guessed = g != null;
      });
      if (g == null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('rescue_photo_unsure'))));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('camera_unavailable'))));
      }
    }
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
        const SizedBox(height: 6),
        Text(context.tr('rescue_whats_wrong'), style: t.textTheme.headlineSmall),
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
        if (p != null) ...[
          const SizedBox(height: 20),
          if (_guessed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(context.tr('rescue_photo_guess', {'problem': context.tr('rescue_p_$p')}),
                  style: t.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
            ),
          _FixCard(problem: p, variant: rescueVariant(p, widget.recipe ?? session.recipe)),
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

class _FixCard extends StatelessWidget {
  const _FixCard({required this.problem, required this.variant});
  final String problem;
  final String variant;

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
          Text(context.tr('rescue_can_it_be_saved'), style: t.textTheme.labelLarge),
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
        ]),
      ),
    );
  }
}
