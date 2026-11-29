import 'package:flutter/material.dart';

import '../core/l10n.dart';
import '../models/recipe.dart';

/// Calories + macro bars. Bars show each macro's share of energy.
class NutritionPanel extends StatelessWidget {
  const NutritionPanel({super.key, required this.perServing, required this.servings});
  final Nutrition perServing;
  final int servings;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final n = perServing;
    final kcalP = n.protein * 4, kcalC = n.carbs * 4, kcalF = n.fat * 9;
    final total = (kcalP + kcalC + kcalF).clamp(1, double.infinity);
    Widget bar(String label, double grams, double share, Color c) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            SizedBox(width: 78, child: Text(label, style: t.textTheme.bodyMedium)),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: share,
                  minHeight: 12,
                  color: c,
                  backgroundColor: c.withValues(alpha: 0.15),
                ),
              ),
            ),
            SizedBox(
              width: 64,
              child: Text('${grams.toStringAsFixed(grams < 10 ? 1 : 0)} g',
                  textAlign: TextAlign.right, style: t.textTheme.titleSmall),
            ),
          ]),
        );
    if (n.isEmpty) {
      return Text(context.tr('nutrition_unknown'), style: t.textTheme.bodyMedium);
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(n.kcal.round().toString(), style: t.textTheme.displaySmall?.copyWith(color: t.colorScheme.primary)),
            const SizedBox(width: 6),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(context.tr('kcal_per_serving'), style: t.textTheme.bodyMedium),
            ),
          ]),
          Text(context.tr('total_for_servings', {'n': servings, 'kcal': (n.kcal * servings).round()}),
              style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          if (n.protein + n.carbs + n.fat > 0) ...[
            const SizedBox(height: 10),
            bar(context.tr('protein'), n.protein, kcalP / total, const Color(0xFFD9534F)),
            bar(context.tr('carbs'), n.carbs, kcalC / total, const Color(0xFFE8A33D)),
            bar(context.tr('fat'), n.fat, kcalF / total, const Color(0xFF4F9D69)),
          ],
        ]),
      ),
    );
  }
}
