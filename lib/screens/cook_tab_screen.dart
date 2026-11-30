import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../widgets/ifee_icon.dart';
import '../models/filters.dart';
import '../models/recipe.dart';
import '../state/content_provider.dart';
import '../state/cook_session_provider.dart';
import '../state/planner_provider.dart';
import '../state/settings_provider.dart';
import '../widgets/food_image.dart';
import '../widgets/recipe_card.dart';
import 'cook_mode_screen.dart';

/// Cook tab: resume the live session, today's planned meals, quick cooks.
class CookTabScreen extends StatelessWidget {
  const CookTabScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final session = context.watch<CookSessionProvider>();
    final planner = context.watch<PlannerProvider>();
    final settings = context.watch<SettingsProvider>();
    final content = context.read<ContentProvider>();
    final today = DateTime.now().weekday - 1;
    final todays = planner.week == mondayOf(DateTime.now())
        ? planner.meals.where((m) => m.day == today).toList()
        : const [];

    return SafeArea(
      bottom: false,
      child: ListView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 30), children: [
        Text(context.tr('nav_cook'), style: t.textTheme.headlineSmall),
        const SizedBox(height: 14),
        if (session.active && session.recipe != null)
          Card(
            color: t.colorScheme.primary,
            child: InkWell(
              onTap: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const CookModeScreen())),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  FoodImage(recipe: session.recipe!, width: 64, height: 64, radius: 14, emojiSize: 28),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(context.tr('continue_cooking'),
                          style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.onPrimary)),
                      Text(session.recipe!.localizedTitle(context.lang),
                          style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.onPrimary)),
                      Text(
                          context.tr('step_x_of_y',
                              {'x': session.stepIndex + 1, 'y': session.recipe!.steps.length}),
                          style: TextStyle(color: t.colorScheme.onPrimary.withValues(alpha: 0.85))),
                    ]),
                  ),
                  Icon(Icons.play_circle_fill_rounded, size: 40, color: t.colorScheme.onPrimary),
                ]),
              ),
            ),
          )
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(children: [
                const IfeeIcon(pose: IfeePose.waving, dimension: 80),
                const SizedBox(width: 14),
                Expanded(child: Text(context.tr('cook_tab_intro'), style: t.textTheme.bodyLarge)),
              ]),
            ),
          ),
        if (todays.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text(context.tr('on_your_plan_today'), style: t.textTheme.titleLarge),
          const SizedBox(height: 8),
          for (final m in todays)
            FutureBuilder<Recipe?>(
              future: content.recipe(m.recipeId),
              builder: (ctx, s) => s.data == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: RecipeTile(
                        recipe: s.data!,
                        trailing: IconButton.filled(
                          tooltip: context.tr('start_cooking'),
                          onPressed: () => startCooking(context, s.data!),
                          icon: const Icon(Icons.play_arrow_rounded),
                        ),
                      ),
                    ),
            ),
        ],
        const SizedBox(height: 22),
        Text(context.tr('quick_cooks'), style: t.textTheme.titleLarge),
        Text(context.tr('quick_cooks_sub'), style: t.textTheme.bodySmall),
        const SizedBox(height: 8),
        FutureBuilder(
          future: content.repo.recipes(RecipeQuery(countryId: settings.countryId, filter: RecipeFilter.quick), limit: 8),
          builder: (ctx, s) {
            final items = s.data?.items ?? const <Recipe>[];
            if (s.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            content.remember(items);
            return Column(children: [
              for (final r in items)
                Padding(padding: const EdgeInsets.only(bottom: 10), child: RecipeTile(recipe: r)),
            ]);
          },
        ),
      ]),
    );
  }
}
