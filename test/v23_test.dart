import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ifood/models/family_recipe.dart';
import 'package:ifood/services/grandma_service.dart';
import 'package:ifood/data/v23_repository.dart';
import 'package:ifood/models/recipe.dart';
import 'package:ifood/models/store.dart';
import 'package:ifood/models/taste_dna.dart';
import 'package:ifood/screens/store_screens.dart' show parseStoreQuery;
import 'package:ifood/data/ingredient_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const dishes = [KnownDish('Egusi Soup', 'nigeria', ['Egusi'])];
  test('vague amounts become estimates, never blank', () {
    final r = GrandmaService.parseTranscript(
      'This is my egusi soup. First you put small-small palm oil in the pot and heat it for 5 minutes. '
      'Then add 2 cups of egusi and three scotch bonnets. Stir it well, don\'t let it burn. '
      'Add crayfish and salt to taste then cover and simmer for twenty minutes. My mother taught me this in the village.',
      dishes: dishes,
    );
    expect(r.title, 'Egusi Soup');
    expect(r.countryId, 'nigeria');
    final palm = r.ingredients.firstWhere((i) => i.name == 'Palm oil');
    expect(palm.amount, 1);
    expect(palm.unit, 'cooking spoon');
    expect(palm.isEstimated, true);
    expect(palm.originalPhrase, contains('small-small'));
    final egusi = r.ingredients.firstWhere((i) => i.name == 'Egusi');
    expect(egusi.amount, 2);
    expect(egusi.unit, 'cup');
    expect(egusi.isEstimated, false);
    final bonnet = r.ingredients.firstWhere((i) => i.name == 'Scotch bonnet');
    expect(bonnet.amount, 3);
    for (final i in r.ingredients) {
      expect(i.amount, greaterThan(0));
      expect(i.unit, isNotEmpty);
    }
    expect(r.steps.any((s) => s.timerSec == 1200), true);
    expect(r.steps.any((s) => s.tip.isNotEmpty), true);
    expect(r.story, contains('mother'));
  });

  test('silent audio does not crash', () {
    final r = GrandmaService.parseTranscript('   ');
    expect(r.isEmpty, true);
  });

  test('share json roundtrip keeps estimates', () {
    final f = FamilyRecipe(
      id: 'x', ownerId: 'u', title: 'Stew', countryId: 'ghana', createdAt: DateTime(2026),
      ingredients: const [FamilyIngredient(name: 'Palm oil', amount: 1, unit: 'cooking spoon', isEstimated: true, originalPhrase: 'small-small palm oil')],
      steps: const [FamilyStep(order: 1, instruction: 'Fry', timerSec: 60)],
    );
    final g = FamilyRecipe.fromShareJson(f.toShareJson());
    expect(g.ingredients.single.isEstimated, true);
    expect(g.steps.single.timerSec, 60);
  });

  test('manual checklist has 200 ingredients', () {
    expect(kAllCatalogIngredients.length, 200);
  });

  test('store query parsing', () {
    final p = parseStoreQuery('Where do I find Scotch Bonnet in London?', ['London', 'Houston']);
    expect(p.ingredient, 'Scotch bonnet');
    expect(p.city, 'London');
  });

  test('stock badge states come only from confirmations', () {
    final now = DateTime.now();
    var inv = const StoreInventory(storeId: 's', ingredientId: 'scotch-bonnet');
    expect(inv.status(now), StockStatus.unknown);
    for (var i = 0; i < 3; i++) {
      inv = inv.apply(Confirmation(storeId: 's', ingredientId: 'scotch-bonnet', kind: ConfirmKind.inStock, at: now));
    }
    expect(inv.status(now), StockStatus.inStock);
    expect(inv.confirmCount, 3);
    expect(inv.status(now.add(const Duration(hours: 30))), StockStatus.stale);
    inv = inv.apply(Confirmation(storeId: 's', ingredientId: 'scotch-bonnet', kind: ConfirmKind.soldOut, at: now));
    expect(inv.status(now), StockStatus.soldOut);
    inv = inv.apply(Confirmation(storeId: 's', ingredientId: 'scotch-bonnet', kind: ConfirmKind.price, at: now, price: 1.5));
    expect(inv.priceHistory.single.price, 1.5);
  });

  test('your version: 2 scotch bonnets -> 3 for a spice-7 cook; 20 min -> 22 on electric', () {
    const r = Recipe(id: 'r', countryId: 'nigeria', title: 'Stew', slug: 'stew', ingredients: [
      Ingredient(key: 'sb', name: 'Scotch bonnet', amount: 2, unit: 'piece', aisle: 'produce'),
      Ingredient(key: 'bp', name: 'Red bell pepper', amount: 2, unit: 'piece', aisle: 'produce'),
    ], steps: [
      RecipeStep(order: 1, instruction: 'Simmer the stew', timerSec: 1200),
    ]);
    final mine = personalise(r, const TasteDna(spice: 7, stoveType: 'electric'));
    expect(mine.ingredients[0].amount, 3);
    expect(mine.ingredients[1].amount, 2);
    expect(mine.steps[0].timerSec, 1320);
    // Two timer extensions -> next time the time is added.
    const ins = RecipeInsight(timerExtensions: {0: 2}, extraSec: {0: 240});
    expect(personalise(r, const TasteDna(stoveType: 'gas'), insight: ins).steps[0].timerSec, 1320);
  });

  test('taste dna learns from feedback, defaults per PRD', () {
    const d = TasteDna.defaults;
    expect([d.spice, d.salt, d.thickness, d.oil, d.authenticity, d.stoveType, d.skillLevel], [5, 5, 'normal', 'normal', 90, 'electric', 'beginner']);
    final n = d.learn(spiceFeel: -2, saltFeel: 1, thickFeel: 0);
    expect(n.spice, greaterThan(5));
    expect(n.salt, lessThan(5));
    expect(n.cooks, 1);
  });

  test('private family recipes never appear in community lists', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = FamilyRecipeRepository(await SharedPreferences.getInstance());
    FamilyRecipe mk(String id, FamilyPrivacy p) => FamilyRecipe(id: id, ownerId: 'u', title: id, countryId: 'ghana', ingredients: const [], steps: const [], privacy: p, createdAt: DateTime(2026));
    await repo.save(mk('a', FamilyPrivacy.private));
    await repo.save(mk('b', FamilyPrivacy.family));
    await repo.save(mk('c', FamilyPrivacy.community));
    final page = await repo.community('ghana');
    expect(page.items.map((r) => r.id), ['c']);
    final mine = await repo.mine('u', limit: 2);
    expect(mine.items.length, 2);
    expect(mine.hasMore, true);
    final next = await repo.mine('u', cursor: mine.cursor, limit: 2);
    expect(next.items.length, 1);
  });

  test('stores seed: 50 real shops, no invented stock', () {
    final f = File('assets/data/stores.json');
    final list = (jsonDecode(f.readAsStringSync()) as List).map((e) => Store.fromJson(e as Map)).toList();
    expect(list.length, 50);
    expect(list.where((s) => s.city == 'London').length, 20);
    expect(list.where((s) => s.country == 'us').length, 15);
    expect(list.where((s) => s.country == 'nigeria').length, 15);
    expect(list.every((s) => s.seedData && s.source.isNotEmpty), true);
  });
}
