import '../models/allergy.dart';
import '../models/recipe.dart';
import 'allergen_rules.dart';
import 'shopping_service.dart';

/// The 5 tabs on a Country page.
enum DishTab {
  soups('tab_soups_stews'),
  grains('tab_rice_grains'),
  meatFish('tab_meat_fish'),
  street('tab_street_food'),
  sweetDrinks('tab_desserts_drinks');

  const DishTab(this.l10nKey);
  final String l10nKey;

  static const _meaty = {'chicken', 'beef', 'goat', 'lamb', 'pork', 'fish', 'seafood'};

  static DishTab of(Recipe r) {
    if (r.isDrink || r.category == 'dessert' || r.tags.contains('dessert')) return DishTab.sweetDrinks;
    switch (r.category) {
      case 'soup':
      case 'stew':
        return DishTab.soups;
      case 'rice':
      case 'bread':
        return DishTab.grains;
      case 'street':
      case 'snack':
        return DishTab.street;
      case 'breakfast':
        return r.tags.contains('street-food') ? DishTab.street : DishTab.grains;
    }
    if (r.tags.contains('street-food')) return DishTab.street;
    if (r.tags.contains('soup')) return DishTab.soups;
    if (r.tags.contains('rice')) return DishTab.grains;
    if (r.tags.any(_meaty.contains)) return DishTab.meatFish;
    // Sides, salads and vegetarian mains sit with the staples they are eaten with.
    return DishTab.grains;
  }
}

/// "Easy" / "Medium" / "Hard".
String difficultyKey(Recipe r) => switch (r.difficulty) {
      Difficulty.beginner => 'diff_easy',
      Difficulty.intermediate => 'diff_medium',
      Difficulty.chef => 'diff_hard',
    };

const _budgetPerServingUk = 2.5;
const _fxRough = {'uk': 1.0, 'us': 1.3, 'ng': 1100.0, 'gh': 13.0};

/// Estimated cost of one serving in the local currency.
double costPerServing(Recipe r, String location) {
  final total = r.ingredients.fold<double>(0, (a, i) => a + estimateCost(i, location));
  return total / (r.servings <= 0 ? 1 : r.servings);
}

/// True when one serving costs about £2.50 (or the local equivalent) or less.
bool isBudget(Recipe r, String location) =>
    costPerServing(r, location) <= _budgetPerServingUk * (_fxRough[priceLocation(location)] ?? 1.3);

/// Taste Trust Score: how complete and checked a recipe is, out of 100. It is NOT a
/// rating from cooks — it rewards exact amounts, timed steps, tips, nutrition, a video,
/// real prices and translations, and the most for IFOOD's fully curated recipes.
int tasteTrustScore(Recipe r) {
  var s = 50;
  if (r.ingredients.isNotEmpty && r.ingredients.every((i) => i.unit == 'to taste' || i.amount > 0)) s += 12;
  if (r.steps.isNotEmpty) {
    final timed = r.steps.where((x) => x.timerSec > 0).length / r.steps.length;
    s += (10 * timed).round();
  }
  if (r.steps.length >= 4) s += 5;
  if (r.nutrition.kcal > 0) s += 4;
  if (r.ingredients.any((i) => i.nutrition != null)) s += 3;
  if (r.ingredients.any((i) => i.cost.isNotEmpty)) s += 4;
  if (r.steps.any((x) => x.tip.isNotEmpty)) s += 3;
  if (r.translations.isNotEmpty) s += 3;
  if (r.hasVideo) s += 4;
  if (r.verifiedBy != null) s += 2;
  return s.clamp(0, 100);
}

final _allergyCache = <String, Set<Allergen>>{};

/// Allergens the recipe's ingredients (probably) contain.
Set<Allergen> allergyTags(Recipe r) => _allergyCache.putIfAbsent(r.id, () {
      final out = <Allergen>{};
      for (final i in r.ingredients) {
        out.addAll(allergensOf(i.name).$1);
      }
      return out;
    });
