import 'package:flutter_test/flutter_test.dart';
import 'package:ifood/models/family_recipe.dart';
import 'package:ifood/services/grandma_service.dart';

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
}
