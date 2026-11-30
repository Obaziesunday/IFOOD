import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ifood/data/local_content_repository.dart';
import 'package:ifood/models/filters.dart';
import 'package:ifood/models/recipe.dart';
import 'package:ifood/screens/rescue_screen.dart';
import 'package:ifood/services/auth_service.dart';
import 'package:ifood/services/budget_planner.dart';
import 'package:ifood/services/fridge_matcher.dart';
import 'package:ifood/services/vision_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Recipe r(String id, List<String> ings, {String category = 'main', List<String> tags = const []}) => Recipe.fromJson({
      'id': 'nigeria-$id',
      'countryId': 'nigeria',
      'title': id,
      'servings': 4,
      'category': category,
      'tags': tags,
      'ingredients': [for (final i in ings) {'name': i, 'amount': 1, 'unit': 'piece', 'aisle': 'produce'}],
    });

void main() {
  final repo = LocalContentRepository(reader: (p) async => File(p).readAsString());
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('All countries', () {
    test('195 countries, 10 signature first, paginated + searchable', () async {
      final all = await repo.countries();
      expect(all.length, 195);
      expect(all.take(10).every((c) => c.signature), isTrue);
      final seen = <String>{};
      Object? cursor;
      var more = true;
      while (more) {
        final p = await repo.countriesPage(cursor: cursor, limit: 40);
        seen.addAll(p.items.map((c) => c.id));
        cursor = p.cursor;
        more = p.hasMore;
      }
      expect(seen.length, 195);
      final fr = await repo.countriesPage(search: 'franc');
      expect(fr.items.first.id, 'france');
      final africa = await repo.countriesPage(region: 'Africa', limit: 500);
      expect(africa.items.length, greaterThan(40));
    });

    test('every one of the 195 countries is live with dishes and one Signature dish', () async {
      final countries = await repo.countries();
      expect(countries.length, 195);
      for (final c in countries) {
        final foods = await repo.recipes(RecipeQuery(countryId: c.id), limit: 1000);
        expect(foods.items, isNotEmpty, reason: c.id);
        expect(c.signatureDishId, isNotNull, reason: c.id);
        expect(c.dishCount, greaterThanOrEqualTo(foods.items.length), reason: c.id);
        expect(foods.items.any((r) => r.id == c.signatureDishId && r.isSignature), isTrue, reason: c.id);
        for (final r in foods.items) {
          expect(r.ingredients, isNotEmpty, reason: r.id);
          expect(r.steps, isNotEmpty, reason: r.id);
        }
      }
      final fr = countries.firstWhere((c) => c.id == 'france');
      expect(fr.flagEmoji, '🇫🇷');
    });

    test('Nigeria has the dishes cooks expect', () async {
      final all = [
        ...(await repo.recipes(const RecipeQuery(countryId: 'nigeria'), limit: 1000)).items,
      ];
      final names = all.map((r) => r.title.toLowerCase()).join('|');
      for (final d in ['jollof', 'egusi', 'pepper soup', 'suya', 'akara', 'moi moi', 'ofada', 'fried rice', 'nkwobi', 'banga',
          'pounded yam', 'efo riro', 'puff puff', 'chicken pepper soup', 'amala']) {
        expect(names.contains(d), isTrue, reason: d);
      }
      expect(all.firstWhere((r) => r.title == 'Jollof Rice').isSignature, isTrue);
    });
  });

  group('Eat On A Budget (3 meals)', () {
    test('3 different meals, total within budget', () async {
      final all = (await repo.recipes(const RecipeQuery(), limit: 10000)).items;
      final meals = threeMealsUnder(recipes: all, budget: 20, servings: 2, location: 'uk');
      expect(meals.length, 3);
      expect(meals.map((m) => m.recipe.id).toSet().length, 3);
      expect(meals.fold<double>(0, (a, m) => a + m.cost), lessThanOrEqualTo(20));
      expect(threeMealsUnder(recipes: all, budget: 0.5, servings: 4, location: 'uk'), isEmpty);
    });
  });

  group('Fridge To Feast', () {
    test('covers() distinguishes chicken from chicken stock', () {
      expect(covers('Chicken', 'Chicken thighs, bone-in'), isTrue);
      expect(covers('Chicken', 'Chicken stock'), isFalse);
      expect(covers('Tomato', 'Tomatoes'), isTrue);
      expect(covers('Tomato paste', 'Tomato paste'), isTrue);
    });

    test('70%+ matches sorted by %, staples ignored, no-shopping badge', () async {
      final res = await FridgeMatcher.match(
        recipes: [
          r('a', ['Chicken', 'Onion', 'Tomato', 'Salt', 'Vegetable oil']),
          r('b', ['Chicken', 'Onion', 'Rice', 'Garlic']),
          r('c', ['Beef', 'Yam', 'Okra']),
        ],
        have: {'Chicken', 'Onion', 'Tomato', 'Garlic'},
        location: 'uk',
        pantryFor: (_) async => {},
      );
      expect(res.map((m) => m.recipe.title), ['a', 'b']);
      expect(res.first.percent, 100);
      expect(res.first.noShopping, isTrue);
      expect(res[1].percent, 75);
      expect(res[1].missing.single.ingredient.name, 'Rice');
    });

    test('real data: onion, tomato, rice, chicken finds dishes', () async {
      final all = (await repo.recipes(const RecipeQuery(countryId: 'nigeria'), limit: 1000)).items;
      final res = await FridgeMatcher.match(
        recipes: all,
        have: {'Onion', 'Tomato', 'Rice', 'Chicken', 'Scotch bonnet', 'Bell pepper', 'Tomato paste', 'Stock cube', 'Thyme', 'Curry powder', 'Garlic', 'Ginger'},
        location: 'uk',
        pantryFor: (_) async => {},
      );
      expect(res, isNotEmpty);
      expect(res.every((m) => m.percent >= 70), isTrue);
    });
  });

  group('Eat On A Budget', () {
    test('14 meals, within budget, buy-once groups, cost per meal', () async {
      final all = (await repo.recipes(const RecipeQuery(), limit: 1000)).items;
      final plan = BudgetPlanner.build(recipes: all, family: 4, location: 'uk', budget: 75);
      expect(plan.slots.length, 14);
      expect(plan.slots.map((s) => '${s.day}-${s.mealType}').toSet().length, 14);
      expect(plan.fits, isTrue, reason: 'total ${plan.total}');
      expect(plan.groups, isNotEmpty);
      for (final g in plan.groups) {
        expect(g.recipes.length, 3);
      }
      expect(plan.perMeal, greaterThan(0));
      expect(plan.shopping, isNotEmpty);
    });
  });

  group('Rescue My Dish', () {
    test('variant follows the dish', () {
      expect(rescueVariant('salty', r('x', ['Rice'], category: 'rice')), 'rice');
      expect(rescueVariant('salty', r('x', ['Beef'], tags: ['grill'])), 'dry');
      expect(rescueVariant('thick', r('x', ['Rice'], category: 'rice')), 'sauce');
      expect(guessProblem({'lightness': .1, 'saturation': .3, 'glare': 0, 'contrast': .1}), 'burnt');
    });
  });

  group('Photo AI', () {
    test('pot diagnosis: ranked guesses with confidence and evidence', () {
      final dark = diagnoseFromMetrics({'lightness': .12, 'saturation': .3, 'contrast': .32, 'browning': .05, 'glare': 0});
      expect(dark.first.problem, 'burnt');
      expect(dark.first.confidence, greaterThan(0.3));
      expect(dark.first.evidenceKeys.map((e) => e.$1), contains('ev_dark'));
      final wet = diagnoseFromMetrics({'lightness': .7, 'saturation': .2, 'contrast': .1, 'browning': .02, 'glare': .2});
      expect(wet.first.problem, 'watery');
      // Taste problems are offered, but last.
      expect(wet.last.problem, anyOf('salty', 'spicy'));
      final conf = wet.map((d) => d.confidence).toList();
      expect([...conf]..sort((a, b) => b.compareTo(a)), conf);
    });

    test('no detector available (offline / non-web) → null → manual ticking', () async {
      expect(await VisionService().detectIngredients(Uint8List.fromList([0xFF, 0xD8, 0xFF])), isNull);
    });
  });

  group('Accounts', () {
    test('guest → device email account → log out', () async {
      final prefs = await SharedPreferences.getInstance();
      final a = AuthService(prefs);
      expect(a.hasChosen, isFalse);
      a.continueAsGuest();
      expect(a.isGuest, isTrue);
      expect(await a.signInWithEmail(email: 'bad', password: '123456', create: true), 'login_bad_email');
      expect(await a.signInWithEmail(email: 'ada@example.com', password: 'secret1', name: 'Ada', create: true), isNull);
      expect(a.isSignedIn, isTrue);
      expect(a.displayName, 'Ada');
      await a.signOut();
      expect(a.hasChosen, isFalse);
      expect(await a.signInWithEmail(email: 'ada@example.com', password: 'wrong12', create: false), 'login_wrong_password');
      expect(await a.signInWithEmail(email: 'ada@example.com', password: 'secret1', create: false), isNull);
      expect(await a.signInWithGoogle(), 'login_needs_service');
    });
  });
}
