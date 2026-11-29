import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/units.dart';
import '../models/pantry.dart';
import '../models/plan.dart';
import '../models/recipe.dart';
import '../services/analytics_service.dart';
import '../services/shopping_service.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/planner_provider.dart';
import '../state/settings_provider.dart';
import '../widgets/food_image.dart';
import '../widgets/recipe_card.dart';
import '../widgets/sheets.dart';
import 'login_screen.dart';
import 'shopping_list_screen.dart';

class ShoppingData {
  const ShoppingData(this.groups, this.excluded, this.total);
  final Map<String, List<ShoppingLine>> groups;
  final List<ShoppingLine> excluded;
  final double total;
}

/// Builds this week's merged shopping list (pantry items the user already has are split out).
Future<ShoppingData> loadShopping(BuildContext context) async {
  final content = context.read<ContentProvider>();
  final planner = context.read<PlannerProvider>();
  final settings = context.read<SettingsProvider>();
  final have = context.read<LibraryProvider>().myPantry;
  final lang = context.lang;
  final inputs = <ShoppingRecipeInput>[];
  final pantry = <String, PantryItem>{};
  for (final m in planner.meals) {
    final r = await content.recipe(m.recipeId);
    if (r == null) continue;
    inputs.add(ShoppingRecipeInput(r, m.servings ?? r.servings));
    pantry.addAll(await content.pantryFor(r));
  }
  final all = ShoppingListBuilder.build(
    inputs: inputs,
    location: settings.location,
    pantry: pantry,
    applySwaps: settings.autoSwap,
    lang: lang,
  );
  final groups = <String, List<ShoppingLine>>{};
  final excluded = <ShoppingLine>[];
  var total = 0.0;
  all.forEach((aisle, lines) {
    for (final l in lines) {
      if (have.contains(l.key)) {
        excluded.add(l);
      } else {
        groups.putIfAbsent(aisle, () => []).add(l);
        total += l.cost * (planner.multipliers[l.key] ?? 1);
      }
    }
  });
  return ShoppingData(groups, excluded, total);
}

class PlannerScreen extends StatelessWidget {
  const PlannerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final planner = context.watch<PlannerProvider>();
    final settings = context.watch<SettingsProvider>();
    context.watch<LibraryProvider>();
    final week = planner.week;
    final ml = MaterialLocalizations.of(context);
    final weekKeyStr = '${planner.meals.map((m) => '${m.slotKey}:${m.recipeId}').join(',')}|${settings.location}';

    return SafeArea(
      bottom: false,
      child: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
            child: Row(children: [
              Expanded(child: Text(context.tr('weekly_planner'), style: t.textTheme.headlineSmall)),
              IconButton(
                tooltip: context.tr('previous_week'),
                onPressed: () => planner.shiftWeek(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              TextButton(
                onPressed: () => planner.goToWeek(DateTime.now()),
                child: Text(ml.formatShortMonthDay(week)),
              ),
              IconButton(
                tooltip: context.tr('next_week'),
                onPressed: () => planner.shiftWeek(1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: FutureBuilder<ShoppingData>(
            key: ValueKey(weekKeyStr),
            future: loadShopping(context),
            builder: (ctx, snap) {
              final total = snap.data?.total;
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
                child: Row(children: [
                  Expanded(
                    child: _Stat(
                      label: context.tr('total_meals'),
                      value: '${planner.meals.length}',
                      icon: Icons.restaurant_rounded,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Stat(
                      label: context.tr('estimated_cost'),
                      value: total == null ? '…' : formatMoney(total, priceLocation(settings.location)),
                      icon: Icons.payments_outlined,
                    ),
                  ),
                ]),
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: planner.meals.isEmpty
                      ? null
                      : () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShoppingListScreen())),
                  icon: const Icon(Icons.shopping_basket_rounded),
                  label: Text(context.tr('shopping_list')),
                ),
              ),
              if (planner.meals.isNotEmpty) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: context.tr('clear_week'),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: Text(c.tr('clear_week')),
                        content: Text(c.tr('clear_week_body')),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.tr('cancel'))),
                          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(c.tr('clear'))),
                        ],
                      ),
                    );
                    if (ok == true) planner.clearWeek();
                  },
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
              ],
            ]),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
          sliver: SliverList.builder(
            itemCount: 7,
            itemBuilder: (ctx, day) {
              final date = week.add(Duration(days: day));
              final isToday = DateUtils.isSameDay(date, DateTime.now());
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  shape: isToday
                      ? RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                          side: BorderSide(color: t.colorScheme.primary, width: 2))
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${context.tr(kDayKeys[day])} · ${ml.formatShortMonthDay(date)}',
                          style: t.textTheme.titleMedium),
                      const SizedBox(height: 8),
                      for (final mt in MealType.values) _Slot(day: day, mealType: mt),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.icon});
  final String label, value;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Icon(icon, color: t.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value, style: t.textTheme.titleLarge),
              Text(label, style: t.textTheme.bodySmall),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Slot extends StatelessWidget {
  const _Slot({required this.day, required this.mealType});
  final int day;
  final MealType mealType;

  Future<void> _pick(BuildContext context) async {
    if (!await requireLogin(context, 'login_reason_plan') || !context.mounted) return;
    final settings = context.read<SettingsProvider>();
    final r = await showRecipePicker(context, initialCountryId: settings.countryId);
    if (!context.mounted) return;
    if (r == null || !context.mounted) return;
    context.read<PlannerProvider>().setMeal(day, mealType, r.id);
    context.read<AnalyticsService>().planCreated(r.id, day, mealType.name);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final planner = context.watch<PlannerProvider>();
    final meal = planner.slot(day, mealType);
    final label = context.tr(mealType.name);
    if (meal == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            alignment: Alignment.centerLeft,
          ),
          onPressed: () => _pick(context),
          icon: const Icon(Icons.add_rounded),
          label: Text(context.tr('add_meal', {'meal': label})),
        ),
      );
    }
    return FutureBuilder<Recipe?>(
      future: context.read<ContentProvider>().recipe(meal.recipeId),
      builder: (ctx, snap) {
        final r = snap.data;
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Material(
            color: t.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: r == null ? null : () => openRecipe(context, r),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  if (r != null) FoodImage(recipe: r, width: 48, height: 48, radius: 10, emojiSize: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(label, style: t.textTheme.labelSmall),
                      Text(r?.localizedTitle(context.lang) ?? '…',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
                    ]),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'remove') planner.removeMeal(day, mealType);
                      if (v == 'replace') _pick(context);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'replace', child: Text(context.tr('replace'))),
                      PopupMenuItem(value: 'remove', child: Text(context.tr('remove'))),
                    ],
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
