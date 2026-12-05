import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../state/v23_providers.dart';
import 'cook_feedback_sheet.dart';
import '../widgets/ifee_icon.dart';
import '../core/l10n.dart';
import '../models/plan.dart';
import '../models/recipe.dart';
import '../services/analytics_service.dart';
import '../services/nutrition_service.dart';
import '../state/cook_session_provider.dart';
import '../state/library_provider.dart';
import '../state/taste_provider.dart';
import '../widgets/nutrition_bars.dart';

/// "You did it!" — after the 10-second feedback sheet: what we learnt + nutrition.
class CookFinishScreen extends StatefulWidget {
  const CookFinishScreen({super.key, required this.recipe, required this.record, this.feedback});
  final Recipe recipe;
  final CookSessionRecord record;

  /// From the 10-second feedback sheet (null if skipped).
  final CookFeedback? feedback;
  @override
  State<CookFinishScreen> createState() => _CookFinishScreenState();
}

class _CookFinishScreenState extends State<CookFinishScreen> {
  void _done() {
    final rec = widget.record;
    context.read<LibraryProvider>().addHistory(rec);
    final session = context.read<CookSessionProvider>();
    final fb = widget.feedback;
    session.saveRemote(rec, feedback: fb?.toJson());
    session.close();
    if (fb != null) {
      context.read<TasteProvider>().recordCook(widget.recipe, rating: fb.rating, spice: rec.spiceRating);
    }
    context.read<AnalyticsService>().cookCompleted(widget.recipe.id, fb?.rating);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final mins = widget.record.endTime?.difference(widget.record.startTime).inMinutes ?? 0;
    final dna = context.watch<TasteDnaProvider>().dna;
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const Center(child: IfeeIcon(pose: IfeePose.bowl, size: IfeeSize.large)),
          Text(context.tr('you_did_it'), textAlign: TextAlign.center, style: t.textTheme.displaySmall),
          const SizedBox(height: 6),
          Text(
            context.tr('you_cooked', {'dish': widget.recipe.localizedTitle(context.lang), 'n': mins < 1 ? 1 : mins}),
            textAlign: TextAlign.center,
            style: t.textTheme.bodyLarge,
          ),
          if (widget.feedback != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Ds.mint, borderRadius: BorderRadius.circular(Ds.rCard)),
              child: Text(context.tr('fb_learnt', {'spice': dna.spice.toStringAsFixed(0), 'salt': dna.salt.toStringAsFixed(0)}), textAlign: TextAlign.center),
            ),
          ],
          const SizedBox(height: 22),
          Text(context.tr('nutrition'), style: t.textTheme.titleLarge),
          const SizedBox(height: 8),
          NutritionPanel(
            perServing: context.read<NutritionCalculator>().perServing(widget.recipe),
            servings: widget.recipe.servings,
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _done, child: Text(context.tr('done'))),
        ]),
      ),
    );
  }
}
