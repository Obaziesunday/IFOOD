import 'package:flutter/material.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/family_recipe.dart';

const kDraftYellow = Color(0xFFF6D55C);
const kVerifiedGreen = Color(0xFF2E7D32);

String fmtAmount(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  const fr = {25: '¼', 50: '½', 75: '¾'};
  final whole = v.floor(), part = v - whole;
  final f = fr[(part * 100).round()];
  if (f != null) return whole == 0 ? f : '$whole$f';
  return v.toStringAsFixed(1);
}

/// "DRAFT — Needs Mum's Approval" (yellow) / "Verified by Mama — Ada ✓" (green).
class FamilyStatusBadge extends StatelessWidget {
  const FamilyStatusBadge({super.key, required this.recipe});
  final FamilyRecipe recipe;
  @override
  Widget build(BuildContext context) {
    final r = recipe;
    final (bg, fg, icon, text) = switch (r.status) {
      FamilyStatus.verified => (kVerifiedGreen, Colors.white, Icons.verified_rounded, context.tr('gm_verified_by', {'name': r.verifiedBy.isEmpty ? r.mumName : r.verifiedBy})),
      FamilyStatus.pending => (kDraftYellow, Ds.ink, Icons.schedule_rounded, context.tr('gm_waiting_for', {'name': r.mumName.isEmpty ? context.tr('gm_mum') : r.mumName})),
      FamilyStatus.changes => (const Color(0xFFFFE0B2), Ds.ink, Icons.mic_rounded, context.tr('gm_changes_asked')),
      FamilyStatus.draft => (kDraftYellow, Ds.ink, Icons.edit_note_rounded, context.tr('gm_draft_badge')),
    };
    return Semantics(
      label: text,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(Ds.rPill)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 17, color: fg),
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13, letterSpacing: 0.3))),
        ]),
      ),
    );
  }
}

/// One ingredient line: "~1 cooking spoon Palm oil  [Estimated]  “small-small palm oil”".
class FamilyIngredientRow extends StatelessWidget {
  const FamilyIngredientRow({super.key, required this.ingredient, this.onTap, this.onDelete});
  final FamilyIngredient ingredient;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  @override
  Widget build(BuildContext context) {
    final i = ingredient;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 104,
            child: Text('${i.isEstimated ? '~' : ''}${fmtAmount(i.amount)} ${unitLabel(i.unit, i.amount)}',
                style: const TextStyle(fontWeight: FontWeight.w700, color: Ds.ink, fontSize: 15)),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
                Text(i.name, style: const TextStyle(fontSize: 15, color: Ds.ink)),
                if (i.isEstimated)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: kDraftYellow.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(10)),
                    child: Text(context.tr('gm_estimated'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Ds.ink)),
                  ),
              ]),
              if (i.originalPhrase.isNotEmpty && i.originalPhrase.toLowerCase() != i.name.toLowerCase())
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('“${i.originalPhrase}”', style: const TextStyle(fontStyle: FontStyle.italic, color: Ds.grey, fontSize: 13)),
                ),
            ]),
          ),
          if (onDelete != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: context.tr('remove'),
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: onDelete,
            ),
        ]),
      ),
    );
  }
}

class FamilyStepRow extends StatelessWidget {
  const FamilyStepRow({super.key, required this.step, this.onTap, this.onDelete});
  final FamilyStep step;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(radius: 13, backgroundColor: Ds.ink, child: Text('${step.order}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(step.instruction, style: const TextStyle(fontSize: 15, color: Ds.ink, height: 1.35)),
                if (step.timerSec > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(children: [
                      const Icon(Icons.timer_outlined, size: 15, color: Ds.grey),
                      const SizedBox(width: 4),
                      Text(context.tr('minutes_short', {'n': (step.timerSec / 60).ceil()}), style: const TextStyle(color: Ds.grey, fontSize: 13)),
                    ]),
                  ),
                if (step.tip.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('💡 ${step.tip}', style: const TextStyle(color: Ds.grey, fontSize: 13.5)),
                  ),
              ]),
            ),
            if (onDelete != null)
              IconButton(visualDensity: VisualDensity.compact, tooltip: context.tr('remove'), icon: const Icon(Icons.close_rounded, size: 18), onPressed: onDelete),
          ]),
        ),
      );
}

/// Read-only recipe body (used by Mum's approval page and family share links).
class FamilyRecipeBody extends StatelessWidget {
  const FamilyRecipeBody({super.key, required this.recipe, this.countryName = ''});
  final FamilyRecipe recipe;
  final String countryName;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(recipe.title, style: Ds.serif(30)),
        if (countryName.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(countryName.toUpperCase(), style: Ds.redLabel),
        ],
        const SizedBox(height: 12),
        FamilyStatusBadge(recipe: recipe),
        if (recipe.story.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(recipe.story, style: const TextStyle(fontStyle: FontStyle.italic, fontSize: 15, height: 1.4)),
        ],
        const SizedBox(height: 20),
        Text(context.tr('ingredients'), style: Ds.serif(22)),
        for (final i in recipe.ingredients) FamilyIngredientRow(ingredient: i),
        const SizedBox(height: 16),
        Text(context.tr('gm_method'), style: Ds.serif(22)),
        for (final s in recipe.steps) FamilyStepRow(step: s),
      ]);
}

/// "cup" → "cups" when the amount is more than one (English units only).
String unitLabel(String unit, double amount) {
  if (amount <= 1 || unit.isEmpty) return unit;
  const plural = {'cup': 'cups', 'piece': 'pieces', 'cooking spoon': 'cooking spoons', 'handful': 'handfuls', 'cube': 'cubes', 'clove': 'cloves', 'pinch': 'pinches', 'bunch': 'bunches', 'tin': 'tins', 'cupful': 'cupfuls', 'leaf': 'leaves', 'bulb': 'bulbs', 'wrap': 'wraps', 'sachet': 'sachets', 'bag': 'bags', 'can': 'cans'};
  return plural[unit] ?? unit;
}
