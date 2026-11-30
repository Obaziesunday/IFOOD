import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ifood/data/local_content_repository.dart';
import 'package:ifood/models/allergy.dart';
import 'package:ifood/models/filters.dart';
import 'package:ifood/services/allergen_rules.dart';
import 'package:ifood/services/allergy_checker.dart';

void main() {
  final repo = LocalContentRepository(reader: (p) async => File(p).readAsString());
  final checker = AllergyChecker(
    allRecipes: () async => (await repo.recipes(const RecipeQuery(), limit: 1000)).items,
    reader: (p) async => File(p).readAsString(),
  );
  AllergyProfile p(Set<Allergen> a, [AllergySeverity s = AllergySeverity.severe]) => AllergyProfile(allergens: a, severity: s);

  group('Brief test examples', () {
    test('"Creamy Pasta" + Dairy = NOT SAFE', () async {
      final r = await checker.check(name: 'Creamy Pasta', profile: p({Allergen.dairy}));
      expect(r.verdict, AllergyVerdict.unsafe);
      expect(r.danger.map((f) => f.ingredient.name), contains('Cream'));
      expect(r.hidden.map((f) => f.ingredient.name), contains('Parmesan cheese'));
    });
    test('"Peanut Stew" + Peanut = NOT SAFE', () async {
      final r = await checker.check(name: 'Peanut Stew', profile: p({Allergen.peanuts}));
      expect(r.verdict, AllergyVerdict.unsafe);
    });
    test('"Jollof Rice" + Gluten = SAFE or CHECK (stock cube)', () async {
      final r = await checker.check(name: 'Jollof Rice', profile: p({Allergen.gluten}));
      expect(r.verdict, anyOf(AllergyVerdict.safe, AllergyVerdict.careful));
      expect(r.danger, isEmpty);
    });
    test('"Sushi" + Fish = NOT SAFE', () async {
      final r = await checker.check(name: 'Sushi', profile: p({Allergen.fish}));
      expect(r.verdict, AllergyVerdict.unsafe);
    });
    test('"Salad" + Nut = CHECK CAREFULLY (hidden in dressing)', () async {
      for (final nut in [Allergen.treeNuts, Allergen.peanuts]) {
        final r = await checker.check(name: 'Salad', profile: p({nut}));
        expect(r.verdict, AllergyVerdict.careful, reason: nut.name);
        expect(r.hidden, isNotEmpty);
      }
    });
  });

  group('Safety rules', () {
    test('Anaphylaxis: CHECK CAREFULLY becomes NOT SAFE', () async {
      final r = await checker.check(name: 'Salad', profile: p({Allergen.treeNuts}, AllergySeverity.anaphylaxis));
      expect(r.verdict, AllergyVerdict.unsafe);
      expect(r.strictApplied, isTrue);
    });
    test('unsure photo → never green', () {
      final r = AllergyChecker.evaluate(
          dish: 'Pizza', dishConfidence: 0.3, ingredients: [AllergyChecker.ingredient('Tomato', Confidence.high)],
          profile: p({Allergen.dairy}), known: true, photoUnsure: true);
      expect(r.verdict, AllergyVerdict.careful);
    });
    test('unknown dish → never green', () async {
      final r = await checker.check(name: 'Grandma special', profile: p({Allergen.eggs}));
      expect(r.verdict, AllergyVerdict.careful);
    });
    test('custom allergy (kiwi) is matched', () {
      final r = AllergyChecker.evaluate(
          dish: 'Fruit salad', dishConfidence: 1, ingredients: [AllergyChecker.ingredient('Kiwi', Confidence.high)],
          profile: const AllergyProfile(custom: ['kiwi']), known: true);
      expect(r.verdict, AllergyVerdict.unsafe);
    });
  });

  group('Ingredient rules', () {
    test('no false alarms on look-alike words', () {
      expect(allergensOf('Coconut milk').$1, isNot(contains(Allergen.dairy)));
      expect(allergensOf('Peanut butter').$1, {Allergen.peanuts});
      expect(allergensOf('Butternut squash').$1, isEmpty);
      expect(allergensOf('Crayfish').$1, {Allergen.shellfish});
      expect(allergensOf('Rice flour').$1, isNot(contains(Allergen.gluten)));
      expect(allergensOf('Water chestnuts').$1, isEmpty);
      expect(allergensOf('Eggplant').$1, isEmpty);
      expect(allergensOf('Soy sauce').$1, containsAll([Allergen.soy, Allergen.gluten]));
      expect(allergensOf('Stock cube').$2, containsAll([Allergen.gluten, Allergen.celery]));
    });
  });
}
