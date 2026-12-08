import 'package:flutter_test/flutter_test.dart';
import 'package:ifood/models/allergy.dart';
import 'package:ifood/services/allergy_checker.dart';
import 'package:ifood/services/allergy_scan_service.dart';

void main() {
  const egusi = IdentifiedDish(
    dish: 'Egusi Soup',
    confidence: 98,
    basis: 'photo_name_ingredients',
    ingredients: [
      ScanIngredient(name: 'Egusi (Ground Melon Seeds)'),
      ScanIngredient(name: 'Red Palm Oil'),
      ScanIngredient(name: 'Ugu Leaf'),
      ScanIngredient(name: 'Ground Crayfish'),
      ScanIngredient(name: 'Stock Cubes (Maggi / Knorr)'),
      ScanIngredient(name: 'Beef'),
      ScanIngredient(name: 'Onion'),
      ScanIngredient(name: 'Scotch Bonnet Pepper'),
      ScanIngredient(name: 'Salt'),
    ],
  );

  test('RED: shellfish allergy + crayfish in the ingredients', () {
    final r = AllergyScanService.check(egusi, egusi.ingredients, const AllergyProfile(allergens: {Allergen.shellfish}));
    expect(r.danger.map((f) => f.ingredient.name), contains('Ground Crayfish'));
    expect(r.verdict, AllergyVerdict.unsafe);
  });

  test('YELLOW: gluten allergy — only the stock cube may hide it', () {
    final r = AllergyScanService.check(egusi, egusi.ingredients, const AllergyProfile(allergens: {Allergen.gluten}));
    expect(r.danger, isEmpty);
    expect(r.hidden.map((f) => f.ingredient.name), ['Stock Cubes (Maggi / Knorr)']);
  });

  test('GREEN: peanut allergy — nothing in egusi soup', () {
    final r = AllergyScanService.check(egusi, egusi.ingredients, const AllergyProfile(allergens: {Allergen.peanuts}));
    expect(r.danger, isEmpty);
    expect(r.hidden, isEmpty);
    expect(r.verdict, AllergyVerdict.safe);
  });

  test('Removing a wrong ingredient changes the result', () {
    final kept = egusi.ingredients.where((i) => !i.name.contains('Crayfish')).toList();
    final r = AllergyScanService.check(egusi, kept, const AllergyProfile(allergens: {Allergen.shellfish}));
    expect(r.danger, isEmpty);
  });

  test('Anaphylaxis keeps the colour from the ingredients (yellow stays yellow)', () {
    final r = AllergyScanService.check(egusi, egusi.ingredients,
        const AllergyProfile(allergens: {Allergen.gluten}, severity: AllergySeverity.anaphylaxis));
    expect(r.danger, isEmpty);
    expect(r.hidden, isNotEmpty);
  });

  test('AI-flagged allergens are added to IFOOD rules, never fewer', () {
    const i = ScanIngredient(name: 'Secret sauce', contains: {Allergen.sesame});
    expect(i.toPredicted().contains, contains(Allergen.sesame));
  });

  test('Usage notes in brackets do not count: "Coarse salt (for the pasta water)" is not gluten', () {
    const d = IdentifiedDish(dish: 'x', confidence: 100, basis: 'name_ingredients', ingredients: [ScanIngredient(name: 'Coarse salt (for the pasta water)')]);
    final r = AllergyScanService.check(d, d.ingredients, const AllergyProfile(allergens: {Allergen.gluten}));
    expect(r.danger, isEmpty);
    expect(r.hidden, isEmpty);
    // A descriptive bracket still counts.
    const e = IdentifiedDish(dish: 'y', confidence: 100, basis: 'name_ingredients', ingredients: [ScanIngredient(name: 'Noodles (wheat)')]);
    expect(AllergyScanService.check(e, e.ingredients, const AllergyProfile(allergens: {Allergen.gluten})).danger, isNotEmpty);
  });
}
