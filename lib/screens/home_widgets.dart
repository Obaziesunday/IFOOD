import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/plan.dart';
import '../state/content_provider.dart';
import '../state/cook_session_provider.dart';
import '../state/library_provider.dart';
import '../state/planner_provider.dart';
import '../widgets/ifee_icon.dart';
import 'cook_mode_screen.dart';
import 'planner_screen.dart';
import 'shell.dart';

String formattedDate(BuildContext context, DateTime d) {
  final lang = context.lang == 'pcm' ? 'en' : context.lang;
  try {
    return DateFormat('EEEE, MMM d', lang).format(d);
  } catch (_) {
    return DateFormat('EEEE, MMM d', 'en').format(d);
  }
}

String greetingKey(DateTime now) => now.hour < 12 ? 'good_morning' : (now.hour < 17 ? 'good_afternoon' : 'good_evening');

/// Items for the bell: live cook, today's plan, dishes to rate, requests in review.
List<(IconData, String, VoidCallback)> updates(BuildContext context) {
  final out = <(IconData, String, VoidCallback)>[];
  final session = context.read<CookSessionProvider>();
  final lib = context.read<LibraryProvider>();
  final planner = context.read<PlannerProvider>();
  final content = context.read<ContentProvider>();
  if (session.active && session.recipe != null) {
    out.add((
      Icons.soup_kitchen_rounded,
      context.tr('update_cooking', {
        'dish': session.recipe!.localizedTitle(context.lang),
        'x': session.stepIndex + 1,
        'y': session.recipe!.steps.length,
      }),
      () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const CookModeScreen())),
    ));
  }
  final today = DateTime.now().weekday - 1;
  if (planner.week == mondayOf(DateTime.now())) {
    for (final m in planner.meals.where((m) => m.day == today)) {
      final r = content.cached(m.recipeId);
      out.add((
        m.mealType == MealType.lunch ? Icons.wb_sunny_outlined : Icons.nightlight_outlined,
        context.tr('update_planned', {'meal': context.tr(m.mealType.name), 'dish': r?.localizedTitle(context.lang) ?? '…'}),
        () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlannerScreen())),
      ));
    }
  }
  final unrated = lib.history.where((h) => h.rating == null).length;
  if (unrated > 0) {
    out.add((Icons.rate_review_outlined, context.tr('update_review', {'n': unrated}), () => Shell.goToTab(context, Shell.profile)));
  }
  if (lib.requests.isNotEmpty) {
    out.add((Icons.how_to_vote_outlined, context.tr('update_requests', {'n': lib.requests.length}), () => Shell.goToTab(context, Shell.profile)));
  }
  return out;
}

Future<void> showUpdatesSheet(BuildContext context) => showModalBottomSheet(
      context: context,
      builder: (ctx) {
        final items = updates(context);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(ctx.tr('updates'), style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              if (items.isEmpty)
                Column(children: [
                  const IfeeIcon(pose: IfeePose.bowl, size: IfeeSize.medium),
                  Text(ctx.tr('all_caught_up'), style: Theme.of(ctx).textTheme.titleMedium),
                ])
              else
                for (final (icon, text, go) in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SoftCard(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      onTap: () {
                        Navigator.pop(ctx);
                        go();
                      },
                      child: Row(children: [
                        Icon(icon, color: Ds.blue),
                        const SizedBox(width: 12),
                        Expanded(child: Text(text)),
                        const Icon(Icons.chevron_right_rounded, color: Ds.grey),
                      ]),
                    ),
                  ),
            ]),
          ),
        );
      },
    );

/// Days in a row (ending today or yesterday) with at least one cook.
int cookingStreak(LibraryProvider lib, [DateTime? now]) {
  final days = lib.history.map((h) => DateTime(h.startTime.year, h.startTime.month, h.startTime.day)).toSet();
  final n = now ?? DateTime.now();
  var d = DateTime(n.year, n.month, n.day);
  if (!days.contains(d)) d = d.subtract(const Duration(days: 1));
  var streak = 0;
  while (days.contains(d)) {
    streak++;
    d = d.subtract(const Duration(days: 1));
  }
  return streak;
}

/// ONE row: Dishes Cooked | Countries Cooked (N of 195) | Streak.
class StatsRow extends StatelessWidget {
  const StatsRow({super.key, this.padding = const EdgeInsets.fromLTRB(20, 14, 20, 0)});
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final lib = context.watch<LibraryProvider>();
    final total = context.read<ContentProvider>().countries.length;
    final streak = cookingStreak(lib);
    Widget cell(IconData icon, String value, String label) => Expanded(
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 18, color: Ds.blue),
              const SizedBox(width: 4),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(value, style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                ),
              ),
            ]),
            const SizedBox(height: 2),
            Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: t.textTheme.bodySmall?.copyWith(color: Ds.grey)),
          ]),
        );
    Widget divider() => Container(width: 1, height: 36, color: Ds.line);
    return Padding(
      padding: padding,
      child: SoftCard(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        child: Row(children: [
          cell(Icons.restaurant_rounded, '${lib.dishesCooked}', context.tr('stat_dishes_cooked_short')),
          divider(),
          cell(Icons.public_rounded, context.tr('n_of_m', {'n': lib.countriesCooked.length, 'm': total}),
              context.tr('stat_countries_cooked_short')),
          divider(),
          cell(Icons.local_fire_department_rounded, context.tr('n_day', {'n': streak}), context.tr('stat_streak')),
        ]),
      ),
    );
  }
}
