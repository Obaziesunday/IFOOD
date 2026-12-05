import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../services/firebase_bootstrap.dart';
import '../state/v23_providers.dart';

/// "Your Version / Original" switch with what changed ("Scotch bonnet 3 (was 2)").
class YourVersionToggle extends StatelessWidget {
  const YourVersionToggle({super.key, required this.diff});
  final List<(String what, String was, String now)> diff;
  @override
  Widget build(BuildContext context) {
    final p = context.watch<TasteDnaProvider>();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: true, icon: const Icon(Icons.person_rounded, size: 18), label: Text(context.tr('ac_your_version'))),
            ButtonSegment(value: false, icon: const Icon(Icons.menu_book_rounded, size: 18), label: Text(context.tr('ac_original'))),
          ],
          selected: {p.yourVersion},
          onSelectionChanged: (v) => p.setYourVersion(v.first),
        ),
        const SizedBox(height: 8),
        if (diff.isEmpty)
          Text(context.tr(p.dna.cooks == 0 ? 'ac_learns_after_cook' : 'ac_matches_original'), style: const TextStyle(color: Ds.grey, fontSize: 13.5))
        else
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (what, was, now) in diff.take(6))
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: p.yourVersion ? Ds.butter : Ds.creamDeep, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  what.startsWith('#')
                      ? context.tr('ac_step_time', {'n': what.substring(1), 'now': now, 'was': was})
                      : context.tr('ac_amount_change', {'what': what, 'now': now, 'was': was}),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
          ]),
      ]),
    );
  }
}

/// "Cooks say:" — from recipe_truth_scores, shown after 10+ cooks.
class CooksSay extends StatelessWidget {
  const CooksSay({super.key, required this.recipeId});
  final String recipeId;
  static final Map<String, Future<Map<String, dynamic>?>> _cache = {};

  static Future<Map<String, dynamic>?> _load(String id) async {
    if (!FirebaseBootstrap.ready) return null;
    try {
      final d = await FirebaseFirestore.instance.collection('recipe_truth_scores').doc(id).get();
      return d.data();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>?>(
        future: _cache[recipeId] ??= _load(recipeId),
        builder: (ctx, snap) {
          final d = snap.data;
          final cooks = (d?['cooks'] as num?)?.toInt() ?? 0;
          if (d == null || cooks < 10) return const SizedBox.shrink();
          final spice = (d['spiceFeelAvg'] as num?)?.toDouble() ?? 0;
          final salt = (d['saltFeelAvg'] as num?)?.toDouble() ?? 0;
          final swaps = (d['topSwaps'] as List? ?? const []).map((e) => '$e').take(2).toList();
          final confusing = (d['confusingSteps'] as Map? ?? const {}).entries.where((e) => (e.value as num) >= 3).map((e) => int.parse('${e.key}') + 1).toList();
          final lines = [
            if (spice >= 0.5) context.tr('cs_too_hot') else if (spice <= -0.5) context.tr('cs_needs_heat'),
            if (salt >= 0.5) context.tr('cs_too_salty') else if (salt <= -0.5) context.tr('cs_needs_salt'),
            if (spice.abs() < 0.5 && salt.abs() < 0.5) context.tr('cs_spot_on'),
            if (swaps.isNotEmpty) context.tr('cs_swaps', {'list': swaps.join(', ')}),
            for (final n in confusing.take(2)) context.tr('cs_step_tricky', {'n': n}),
          ];
          return Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Ds.mint, borderRadius: BorderRadius.circular(Ds.rCard)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('cs_title', {'n': cooks}), style: Ds.serif(18)),
              const SizedBox(height: 4),
              for (final l in lines) Text('• $l'),
            ]),
          );
        },
      );
}
