import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../widgets/ifee_icon.dart';
import '../core/design.dart';
import '../core/l10n.dart';
import '../services/allergy_checker.dart';
import '../state/allergy_provider.dart';
import '../core/units.dart';
import '../models/plan.dart';
import '../services/budget_planner.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/planner_provider.dart';
import '../state/settings_provider.dart';
import '../state/taste_provider.dart';
import '../widgets/recipe_card.dart';
import '../widgets/sheets.dart' show kDayKeys;
import 'shell.dart';

/// Eat On A Budget: family size + shop + budget → 7-day Lunch & Dinner plan.
class BudgetScreen extends StatefulWidget {
  const BudgetScreen({super.key});
  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> {
  int _family = 4;
  late String _shop; // uk / us / ng / gh
  int _tier = 0;
  Future<BudgetPlan>? _plan;
  bool _applied = false;

  @override
  void initState() {
    super.initState();
    final loc = context.read<SettingsProvider>().location;
    _shop = const {'uk', 'us', 'ng', 'gh'}.contains(loc) ? loc : 'uk';
  }

  String get _localMarket => _shop == 'gh' ? 'gh' : 'ng';

  void _build() {
    final content = context.read<ContentProvider>();
    final taste = context.read<TasteProvider>();
    final budget = kBudgetTiers[_shop]![_tier];
    final allergy = context.read<AllergyProvider>().profile;
    setState(() {
      _applied = false;
      _plan = content.allRecipes().then((all) => BudgetPlanner.build(
            // Never plan meals with the user's allergens (anaphylaxis: not even "may contain").
            recipes: allergy.isEmpty
                ? all
                : all.where((r) {
                    final h = AllergyChecker.recipeHits(r, allergy);
                    return h.definite.isEmpty && (!allergy.strict || h.possible.isEmpty);
                  }).toList(),
            family: _family,
            location: _shop,
            budget: budget,
            preference: taste.score,
          ));
    });
  }

  void _apply(BudgetPlan p) {
    context.read<PlannerProvider>().replaceWeek([
      for (final s in p.slots) PlannedMeal(day: s.day, mealType: s.mealType, recipeId: s.recipe.id, servings: p.family),
    ]);
    final lib = context.read<LibraryProvider>();
    lib.setBudgetPlan({
      'total': p.total,
      'budget': p.budget,
      'location': p.location,
      'family': p.family,
      'meals': p.slots.length,
      'createdAt': DateTime.now().toIso8601String(),
    });
    if (p.fits) lib.addSaving(p.location, p.budget - p.total);
    setState(() => _applied = true);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(context.tr('budget_applied')),
      action: SnackBarAction(
        label: context.tr('nav_planner'),
        onPressed: () {
          Navigator.of(context).popUntil((r) => r.isFirst);
          Shell.goToTab(context, 1);
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final shops = [('uk', '🇬🇧', 'Tesco'), ('us', '🇺🇸', 'Walmart'), (_localMarket, _localMarket == 'gh' ? '🇬🇭' : '🇳🇬', context.tr('local_market'))];
    final tiers = kBudgetTiers[_shop]!;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('eat_on_a_budget'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
        Row(children: [
          Expanded(child: Text(context.tr('budget_sub'), style: t.textTheme.bodyLarge)),
          const IfeeIcon(pose: IfeePose.bowl, dimension: 110),
        ]),
        const SizedBox(height: 14),
        Text(context.tr('family_size'), style: t.textTheme.titleSmall),
        const SizedBox(height: 6),
        Row(children: [
          IconButton.filledTonal(
            onPressed: _family > 1 ? () => setState(() => _family--) : null,
            icon: const Icon(Icons.remove_rounded),
          ),
          Expanded(
            child: Text(context.tr('people_n', {'n': _family}), textAlign: TextAlign.center, style: t.textTheme.titleLarge),
          ),
          IconButton.filledTonal(
            onPressed: _family < 10 ? () => setState(() => _family++) : null,
            icon: const Icon(Icons.add_rounded),
          ),
        ]),
        const SizedBox(height: 16),
        Text(context.tr('shop'), style: t.textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (code, flag, name) in shops)
            ChoiceChip(
              label: Text('$flag $name'),
              selected: _shop == code,
              onSelected: (_) => setState(() {
                _shop = code;
                _plan = null;
              }),
            ),
        ]),
        const SizedBox(height: 16),
        Text(context.tr('weekly_budget'), style: t.textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (var i = 0; i < tiers.length; i++)
            ChoiceChip(
              label: Text(formatMoney(tiers[i], _shop).replaceAll('.00', '')),
              selected: _tier == i,
              onSelected: (_) => setState(() {
                _tier = i;
                _plan = null;
              }),
            ),
        ]),
        if (context.watch<AllergyProvider>().hasAllergies)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Row(children: [
              const Icon(Icons.health_and_safety_outlined, size: 18, color: Ds.blue),
              const SizedBox(width: 6),
              Expanded(child: Text(context.tr('budget_skips_allergens'), style: t.textTheme.bodySmall)),
            ]),
          ),
        const SizedBox(height: 20),
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            onPressed: _build,
            icon: const Icon(Icons.savings_rounded),
            label: Text(context.tr('build_my_week')),
          ),
        ),
        if (_plan != null)
          FutureBuilder<BudgetPlan>(
            future: _plan,
            builder: (ctx, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(padding: EdgeInsets.all(20), child: Center(child: IfeeLoading(size: IfeeSize.medium)));
              }
              if (snap.data == null || snap.data!.slots.isEmpty) {
                return Padding(padding: const EdgeInsets.all(20), child: Text(context.tr('budget_failed')));
              }
              return _PlanView(plan: snap.data!, applied: _applied, onApply: () => _apply(snap.data!));
            },
          ),
      ]),
    );
  }
}

class _PlanView extends StatelessWidget {
  const _PlanView({required this.plan, required this.applied, required this.onApply});
  final BudgetPlan plan;
  final bool applied;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final loc = plan.location;
    final ok = plan.fits;
    final color = ok ? const Color(0xFF2E7D32) : const Color(0xFFC0532B);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 22),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(formatMoney(plan.total, loc), style: t.textTheme.headlineMedium?.copyWith(color: color)),
              const SizedBox(width: 8),
              Text(context.tr('of_budget', {'budget': formatMoney(plan.budget, loc)}), style: t.textTheme.bodyMedium),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: (plan.total / plan.budget).clamp(0, 1),
                minHeight: 12,
                color: color,
                backgroundColor: color.withValues(alpha: 0.15),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              ok
                  ? context.tr('budget_fits', {'left': formatMoney(plan.budget - plan.total, loc)})
                  : context.tr('budget_over', {'over': formatMoney(plan.total - plan.budget, loc)}),
              style: t.textTheme.titleSmall?.copyWith(color: color),
            ),
            const SizedBox(height: 4),
            Text(context.tr('budget_per_meal', {
              'meal': formatMoney(plan.perMeal, loc),
              'person': formatMoney(plan.perPersonPerMeal, loc),
            }), style: t.textTheme.bodyMedium),
            if (plan.bulkSaving > 0)
              Text(context.tr('budget_bulk_saving', {'amount': formatMoney(plan.bulkSaving, loc)}), style: t.textTheme.bodySmall),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      SizedBox(
        height: 52,
        child: FilledButton.icon(
          onPressed: applied ? null : onApply,
          icon: Icon(applied ? Icons.check_rounded : Icons.event_available_rounded),
          label: Text(context.tr(applied ? 'budget_plan_added' : 'use_this_plan')),
        ),
      ),
      if (plan.groups.isNotEmpty) ...[
        const SizedBox(height: 22),
        Text(context.tr('buy_once_cook_3'), style: t.textTheme.titleLarge),
        const SizedBox(height: 8),
        for (final g in plan.groups)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Text('🛒', style: TextStyle(fontSize: 24)),
              title: Text(context.tr('buy_once_line', {'item': titleCaseWord(g.core)})),
              subtitle: Text(g.recipes.map((r) => r.localizedTitle(context.lang)).join(' · ')),
            ),
          ),
      ],
      const SizedBox(height: 18),
      Text(context.tr('your_week'), style: t.textTheme.titleLarge),
      const SizedBox(height: 8),
      for (var d = 0; d < 7; d++)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr(kDayKeys[d]), style: t.textTheme.titleSmall),
              for (final s in plan.slots.where((s) => s.day == d))
                InkWell(
                  onTap: () => openRecipe(context, s.recipe),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      SizedBox(width: 64, child: Text(context.tr(s.mealType.name), style: t.textTheme.labelMedium)),
                      Expanded(
                        child: Text(
                          '${context.read<ContentProvider>().country(s.recipe.countryId)?.flagEmoji ?? ''} ${s.recipe.localizedTitle(context.lang)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text('≈ ${formatMoney(s.cost, loc)}', style: t.textTheme.labelLarge),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      const SizedBox(height: 18),
      Text(context.tr('zero_waste_check'), style: t.textTheme.titleLarge),
      const SizedBox(height: 8),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('♻️ ${context.tr('zero_waste_shared', {'n': plan.sharedItems})}', style: t.textTheme.bodyMedium),
            const SizedBox(height: 6),
            if (plan.waste.isEmpty)
              Text('✅ ${context.tr('zero_waste_ok')}', style: t.textTheme.bodyMedium)
            else
              for (final w in plan.waste)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '• ${context.tr(w.useIn == null ? 'zero_waste_left' : 'zero_waste_left_use', {
                      'amount': formatBaseAmount(w.leftover, w.unit),
                      'item': w.item,
                      'dish': w.useIn?.localizedTitle(context.lang) ?? '',
                    })}',
                    style: t.textTheme.bodyMedium,
                  ),
                ),
          ]),
        ),
      ),
      const SizedBox(height: 18),
      Text(context.tr('shopping_list'), style: t.textTheme.titleLarge),
      const SizedBox(height: 8),
      for (final e in plan.shopping.entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
          child: Text(context.tr('aisle_${e.key}'), style: t.textTheme.titleSmall),
        ),
        Card(
          child: Column(children: [
            for (final l in e.value)
              ListTile(
                dense: true,
                title: Text(l.name),
                subtitle: Text(l.amountLabel()),
                trailing: Text(formatMoney(l.cost, loc), style: t.textTheme.labelLarge),
              ),
          ]),
        ),
      ],
      const SizedBox(height: 10),
      Text(context.tr('budget_estimate_note'), style: t.textTheme.bodySmall),
    ]);
  }
}

String titleCaseWord(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
