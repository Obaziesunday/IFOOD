import '../models/recipe.dart';

/// Nutrition calculator. Signature recipes carry per-ingredient macros, so the per-serving
/// figure is computed from the ingredient table; community recipes fall back to the
/// declared per-serving value. Swap [NutritionCalculator] for a real API later.
abstract class NutritionCalculator {
  Nutrition perServing(Recipe r);
}

class TableNutritionCalculator implements NutritionCalculator {
  const TableNutritionCalculator();

  @override
  Nutrition perServing(Recipe r) {
    final withData = r.ingredients.where((i) => i.nutrition != null).toList();
    if (withData.isNotEmpty && withData.length >= r.ingredients.length * 0.6) {
      final total = withData.fold(Nutrition.zero, (a, i) => a + i.nutrition!);
      if (total.kcal > 0) return total.scale(1 / r.servings);
    }
    return r.nutrition;
  }
}
