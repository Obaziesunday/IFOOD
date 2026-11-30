import '../models/plan.dart';
import '../models/recipe.dart';
import 'fridge_matcher.dart' show covers, isStaple;
import 'shopping_service.dart';

/// Ingredients worth buying once and cooking with three times.
const kCoreIngredients = [
  'chicken', 'beef', 'minced beef', 'lamb', 'goat', 'pork', 'fish', 'prawns', 'eggs', 'tofu', 'paneer',
  'rice', 'beans', 'lentils', 'chickpeas', 'potato', 'pasta', 'yam', 'plantain', 'noodles', 'couscous', 'tortillas', 'flour',
];

const _proteinCores = {'chicken', 'beef', 'minced beef', 'lamb', 'goat', 'pork', 'fish', 'prawns', 'eggs', 'tofu', 'paneer'};

const kBudgetTiers = <String, List<double>>{
  'uk': [50, 75, 100],
  'us': [60, 90, 120],
  'ng': [50000, 75000, 100000],
  'gh': [600, 900, 1200],
};

const _mealCategories = {'main', 'rice', 'stew', 'soup', 'street', 'salad'};
const _perishable = {'produce', 'meat', 'fish', 'dairy', 'bakery'};
const _packSize = {'produce': 500.0, 'meat': 500.0, 'fish': 500.0, 'dairy': 500.0, 'bakery': 400.0};

double recipeCost(Recipe r, String loc) =>
    r.ingredients.where((i) => !i.optional).fold(0.0, (a, i) => a + estimateCost(i, loc));

double mealCost(Recipe r, String loc, int family) => recipeCost(r, loc) * family / r.servings;

class PlannedSlot {
  const PlannedSlot(this.day, this.mealType, this.recipe, this.cost);
  final int day;
  final MealType mealType;
  final Recipe recipe;
  final double cost;
}

class CookThreeGroup {
  const CookThreeGroup(this.core, this.recipes);
  final String core;
  final List<Recipe> recipes;
}

class WasteNote {
  const WasteNote({required this.item, required this.leftover, required this.unit, this.useIn});
  final String item;
  final double leftover;
  final String unit;
  final Recipe? useIn;
}

class BudgetPlan {
  const BudgetPlan({
    required this.slots,
    required this.groups,
    required this.shopping,
    required this.total,
    required this.bulkSaving,
    required this.budget,
    required this.location,
    required this.family,
    required this.waste,
    required this.sharedItems,
  });
  final List<PlannedSlot> slots;
  final List<CookThreeGroup> groups;
  final Map<String, List<ShoppingLine>> shopping;
  final double total;
  final double bulkSaving;
  final double budget;
  final String location;
  final int family;
  final List<WasteNote> waste;

  /// Items bought once and used in 2+ meals.
  final int sharedItems;

  bool get fits => total <= budget;
  double get perMeal => slots.isEmpty ? 0 : total / slots.length;
  double get perPersonPerMeal => perMeal / family;
}

/// Eat On A Budget: builds a 7-day Lunch + Dinner plan that fits the budget, grouping
/// meals around core ingredients ("Buy Once, Cook 3 Times").
class BudgetPlanner {
  static BudgetPlan build({
    required List<Recipe> recipes,
    required int family,
    required String location,
    required double budget,
    double Function(Recipe)? preference,
  }) {
    final loc = priceLocation(location);
    final cands = recipes
        .where((r) => !r.isDrink && _mealCategories.contains(r.category) && r.ingredients.length >= 3)
        .toList();
    double cost(Recipe r) => mealCost(r, loc, family) - (preference?.call(r) ?? 0) * 0.01;
    cands.sort((a, b) => cost(a).compareTo(cost(b)));

    bool hasCore(Recipe r, String core) => r.ingredients.any((i) => !isStaple(i) && covers(core, i.name));

    // 1. Anchors: cores whose 3 cheapest meals are cheapest; no recipe reused.
    final byCore = <String, List<Recipe>>{};
    for (final c in kCoreIngredients) {
      byCore[c] = cands.where((r) => hasCore(r, c)).take(60).toList();
    }
    final coreOrder = byCore.entries.where((e) => e.value.length >= 3).toList()
      ..sort((a, b) => a.value.take(3).fold(0.0, (s, r) => s + cost(r)).compareTo(b.value.take(3).fold(0.0, (s, r) => s + cost(r))));
    final used = <String>{};
    final groups = <CookThreeGroup>[];
    final usedCountries = <String, int>{};
    var proteins = 0, others = 0;
    for (final e in coreOrder) {
      if (groups.length == 4) break;
      final isProtein = _proteinCores.contains(e.key);
      if (isProtein && proteins >= 2 || !isProtein && others >= 2) continue;
      final pick = <Recipe>[];
      for (final r in e.value) {
        if (used.contains(r.id) || (usedCountries[r.countryId] ?? 0) >= 4) continue;
        pick.add(r);
        if (pick.length == 3) break;
      }
      if (pick.length < 3) continue;
      for (final r in pick) {
        used.add(r.id);
        usedCountries[r.countryId] = (usedCountries[r.countryId] ?? 0) + 1;
      }
      groups.add(CookThreeGroup(e.key, pick));
      isProtein ? proteins++ : others++;
    }
    // 2. Fill to 14 meals with the cheapest remaining.
    final extras = <Recipe>[];
    for (final r in cands) {
      if (groups.length * 3 + extras.length >= 14) break;
      if (used.add(r.id)) extras.add(r);
    }
    var meals = [for (final g in groups) ...g.recipes, ...extras];

    // 3. Spread each group across the week: round-robin over groups (repeats allowed).
    List<Recipe> spread(List<Recipe> ms) {
      final pool = [...ms];
      final buckets = <List<Recipe>>[];
      for (final g in groups) {
        final b = <Recipe>[];
        for (final r in g.recipes) {
          final i = pool.indexWhere((x) => identical(x, r));
          if (i >= 0) b.add(pool.removeAt(i));
        }
        buckets.add(b);
      }
      buckets.add(pool);
      final out = <Recipe>[];
      var i = 0;
      while (buckets.any((b) => b.isNotEmpty)) {
        final b = buckets[i % buckets.length];
        if (b.isNotEmpty) out.add(b.removeAt(0));
        i++;
      }
      return out;
    }

    (Map<String, List<ShoppingLine>>, double, double) shop(List<Recipe> ms) {
      final list = ShoppingListBuilder.build(
        inputs: [for (final r in ms) ShoppingRecipeInput(r, family)],
        location: loc,
        applySwaps: false,
      );
      var total = 0.0, saving = 0.0;
      for (final lines in list.values) {
        for (final l in lines) {
          final uses = l.recipeTitles.length;
          final disc = uses >= 2 ? ((uses - 1) * 0.1).clamp(0, 0.25) : 0.0;
          saving += l.cost * disc;
          l.cost = l.cost * (1 - disc);
          total += l.cost;
        }
      }
      return (list, total, saving);
    }

    var (list, total, saving) = shop(meals);
    // 4. Over budget? Swap the priciest meal for the cheapest unused one.
    final unused = cands.where((r) => !used.contains(r.id)).toList();
    for (var guard = 0; total > budget && guard < 40; guard++) {
      meals.sort((a, b) => cost(b).compareTo(cost(a)));
      final worst = meals.first;
      var cheaper = unused.firstWhere((r) => cost(r) < cost(worst), orElse: () => worst);
      if (identical(cheaper, worst)) {
        // Out of new dishes: cook one of the cheapest dishes twice this week.
        final counts = <Recipe, int>{};
        for (final m in meals) {
          counts[m] = (counts[m] ?? 0) + 1;
        }
        final repeat = meals.reversed.where((r) => (counts[r] ?? 0) < 2 && cost(r) < cost(worst)).firstOrNull;
        if (repeat == null) break;
        cheaper = repeat;
      }
      unused.remove(cheaper);
      meals = [cheaper, ...meals.skip(1)];
      for (final g in groups) {
        final i = g.recipes.indexOf(worst);
        if (i >= 0) g.recipes[i] = cheaper;
      }
      final ei = extras.indexOf(worst);
      if (ei >= 0) extras[ei] = cheaper;
      (list, total, saving) = shop(meals);
    }

    // 5. Under budget? Upgrade meals to better-loved / Signature dishes (same core
    // ingredient, so "buy once, cook 3 times" still holds) until ~92% of budget.
    // Bigger budgets buy heartier meals: Signature dishes, meat/fish, more ingredients, taste match.
    double quality(Recipe r) =>
        (r.isSignature ? 3 : 0) +
        (preference?.call(r) ?? 0) * 0.5 +
        (r.ingredients.any((i) => i.aisle == 'meat' || i.aisle == 'fish') ? 1.5 : 0) +
        (r.ingredients.length * 0.12).clamp(0, 1.5);
    final target = budget * 0.92;
    for (var guard = 0; guard < 40 && total < target; guard++) {
      Recipe? bestOld, bestNew;
      var bestGain = 0.0;
      for (final old in meals) {
        final group = groups.where((g) => g.recipes.contains(old)).firstOrNull;
        final pool = group == null ? cands : byCore[group.core]!;
        for (final r in pool) {
          if (used.contains(r.id) || meals.contains(r)) continue;
          final gain = quality(r) - quality(old);
          if (gain <= bestGain) continue;
          if (total + mealCost(r, loc, family) - mealCost(old, loc, family) > target) continue;
          bestOld = old;
          bestNew = r;
          bestGain = gain;
        }
      }
      if (bestOld == null || bestNew == null) break;
      used.add(bestNew.id);
      meals = [for (final m in meals) identical(m, bestOld) ? bestNew : m];
      for (final g in groups) {
        final i = g.recipes.indexOf(bestOld);
        if (i >= 0) g.recipes[i] = bestNew;
      }
      final ei = extras.indexOf(bestOld);
      if (ei >= 0) extras[ei] = bestNew;
      final next = shop(meals);
      if (next.$2 > budget) {
        // Undo if the merged list (rounding, shared items) tipped us over.
        meals = [for (final m in meals) identical(m, bestNew) ? bestOld : m];
        for (final g in groups) {
          final i = g.recipes.indexOf(bestNew);
          if (i >= 0) g.recipes[i] = bestOld;
        }
        if (ei >= 0) extras[ei] = bestOld;
        break;
      }
      (list, total, saving) = next;
    }

    final ordered = spread(meals);
    final slots = <PlannedSlot>[];
    for (var i = 0; i < ordered.length && i < 14; i++) {
      final r = ordered[i];
      slots.add(PlannedSlot(i ~/ 2, i.isEven ? MealType.lunch : MealType.dinner, r, mealCost(r, loc, family)));
    }

    // 6. Zero-waste check on perishables bought by weight/volume.
    final waste = <WasteNote>[];
    var shared = 0;
    for (final lines in list.values) {
      for (final l in lines) {
        if (l.recipeTitles.length >= 2) shared++;
        if (!_perishable.contains(l.aisle)) continue;
        for (final e in l.amounts.entries) {
          if (e.key != 'g' && e.key != 'ml') continue;
          final pack = _packSize[l.aisle]!;
          final packs = (e.value / pack).ceil();
          final left = packs * pack - e.value;
          if (left >= 0.35 * pack && left >= 100) {
            final useIn = unused.where((r) => r.ingredients.any((i) => covers(l.name, i.name))).firstOrNull;
            waste.add(WasteNote(item: l.name, leftover: left, unit: e.key, useIn: useIn));
          }
        }
      }
    }
    return BudgetPlan(
      slots: slots,
      groups: groups.where((g) => g.recipes.length >= 3).toList(),
      shopping: list,
      total: total,
      bulkSaving: saving,
      budget: budget,
      location: loc,
      family: family,
      waste: waste,
      sharedItems: shared,
    );
  }
}

/// One meal of a "3 meals under budget" answer: the recipe and its cost per ingredient line.
class BudgetMeal {
  const BudgetMeal(this.recipe, this.lines);
  final Recipe recipe;
  final List<(String name, double cost)> lines;
  double get cost => lines.fold(0, (a, l) => a + l.$2);
}

/// Eat On A Budget (quick): 3 different meals for [servings] people whose total stays under
/// [budget] (local currency of [location]). Returns [] when no 3 meals fit.
List<BudgetMeal> threeMealsUnder({
  required Iterable<Recipe> recipes,
  required double budget,
  required int servings,
  required String location,
  double Function(Recipe)? preference,
}) {
  const skip = {'dessert', 'side', 'bread', 'snack', 'drink', 'salad'};
  BudgetMeal meal(Recipe r) {
    final scale = servings / (r.servings <= 0 ? 1 : r.servings);
    return BudgetMeal(r, [for (final i in r.ingredients) (i.name, estimateCost(i, location, scale: scale))]);
  }

  final all = [
    for (final r in recipes)
      if (!r.isDrink && !skip.contains(r.category) && r.ingredients.isNotEmpty) meal(r),
  ];
  if (all.length < 3) return const [];
  final byCost = [...all]..sort((a, b) => a.cost.compareTo(b.cost));
  if (byCost.take(3).fold<double>(0, (a, m) => a + m.cost) > budget) return const [];

  // Prefer dishes the cook likes and that use the budget well (≈ a third each).
  final target = budget / 3;
  double score(BudgetMeal m) =>
      (preference?.call(m.recipe) ?? 0) + (m.recipe.isSignature ? 0.4 : 0) + 0.6 * (m.cost / target).clamp(0, 1);
  final ranked = [...all]..sort((a, b) => score(b).compareTo(score(a)));

  final picked = <BudgetMeal>[];
  var spent = 0.0;
  for (var slot = 0; slot < 3; slot++) {
    final left = 2 - slot;
    final chosen = ranked.where((m) => !picked.contains(m)).firstWhere(
      (m) {
        // Keep enough money for the cheapest remaining meals.
        final reserve = byCost.where((x) => x != m && !picked.contains(x)).take(left).fold<double>(0, (a, x) => a + x.cost);
        final newCountry = !picked.any((p) => p.recipe.countryId == m.recipe.countryId) || picked.length >= 2;
        return spent + m.cost + reserve <= budget && newCountry && !picked.any((p) => p.recipe.category == m.recipe.category && slot < 2);
      },
      orElse: () => byCost.firstWhere((m) => !picked.contains(m)),
    );
    picked.add(chosen);
    spent += chosen.cost;
  }
  return spent <= budget ? picked : const [];
}
