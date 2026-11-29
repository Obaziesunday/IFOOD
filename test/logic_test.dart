import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ifood/core/text_utils.dart';
import 'package:ifood/core/units.dart';
import 'package:ifood/data/catalog_mapper.dart';
import 'package:ifood/data/local_content_repository.dart';
import 'package:ifood/models/country.dart';
import 'package:ifood/models/filters.dart';
import 'package:ifood/models/pantry.dart';
import 'package:ifood/models/recipe.dart';
import 'package:ifood/services/pantry_query.dart';
import 'package:ifood/services/photo_check_service.dart';
import 'package:ifood/services/shopping_service.dart';
import 'package:ifood/services/voice_command_service.dart';
import 'package:ifood/state/cook_session_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Recipe recipe(String id, List<Map<String, dynamic>> ings, {int servings = 2, List<Map<String, dynamic>>? steps}) =>
    Recipe.fromJson({
      'id': id,
      'countryId': 'nigeria',
      'title': id,
      'servings': servings,
      'ingredients': ings,
      'steps': steps ?? [],
    });

Map<String, dynamic> sig(String cid, int i, {bool video = false}) => {
      'id': '$cid-dish-$i',
      'countryId': cid,
      'title': 'Dish $i',
      'slug': 'dish-$i',
      'type': 'signature',
      'prepMin': 10,
      'cookMin': i.isEven ? 10 : 60,
      'tags': i % 3 == 0 ? ['spicy'] : [],
      'ingredients': [
        {'name': 'Onion', 'amount': 1, 'unit': 'piece', 'aisle': 'produce'}
      ],
      'steps': [
        {'order': 1, 'instruction': 'Cook', 'timerSec': 0}
      ],
      if (video) 'youtubeVideoId': 'abcdefghijk',
    };

LocalContentRepository repoWith(int signatures, {int catalogFoods = 0}) {
  final files = <String, String>{
    'assets/data/countries.json': jsonEncode([
      {'id': 'nigeria', 'name': 'Nigeria', 'adjective': 'Nigerian', 'measurementDefault': 'cups', 'signature': true},
      {'id': 'mexico', 'name': 'Mexico', 'adjective': 'Mexican', 'signature': true},
    ]),
    'assets/data/recipes/nigeria.json': jsonEncode([for (var i = 0; i < signatures; i++) sig('nigeria', i, video: i == 0)]),
    'assets/data/catalog/nigeria.json': jsonEncode({
      'foods': [
        for (var i = 0; i < catalogFoods; i++)
          {
            'name': i == 0 ? 'Banga Soup' : 'Community Dish $i',
            'category': 'soup',
            'tags': ['soup'],
            'prepMin': 10,
            'cookMin': 15,
            'servings': 4,
            'ingredients': [
              {'name': 'Palm nut', 'amount': 400, 'unit': 'g', 'aisle': 'pantry'}
            ],
            'steps': ['Boil for 15 minutes.', 'Serve.'],
            'kcalPerServing': 400,
          }
      ],
      'drinks': [],
    }),
    'assets/data/recipes/mexico.json': jsonEncode([
      {...sig('mexico', 0), 'id': 'mexico-birria-tacos', 'title': 'Birria Tacos', 'slug': 'birria-tacos'}
    ]),
    'assets/data/videos.json': jsonEncode({}),
  };
  return LocalContentRepository(reader: (p) async => files[p] ?? (throw Exception('missing $p')));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Shopping list', () {
    test('merges duplicates: 2 onions + 3 onions = 5 onions', () {
      final a = recipe('a', [
        {'name': 'Onion', 'amount': 2, 'unit': 'piece', 'aisle': 'produce'},
        {'name': 'Rice', 'amount': 500, 'unit': 'g', 'aisle': 'pantry'},
      ]);
      final b = recipe('b', [
        {'name': 'Onions', 'amount': 3, 'unit': 'piece', 'aisle': 'produce'},
        {'name': 'Rice', 'amount': 1, 'unit': 'kg', 'aisle': 'pantry'},
      ]);
      final list = ShoppingListBuilder.build(
        inputs: [ShoppingRecipeInput(a, 2), ShoppingRecipeInput(b, 2)],
        location: 'uk',
      );
      final onion = list['produce']!.single;
      expect(onion.amounts['piece'], 5);
      expect(onion.amountLabel(), '5 pcs');
      expect(list['pantry']!.single.amountLabel(), '1½ kg');
      expect(list.keys.toList(), ['produce', 'pantry']);
    });

    test('scales by servings and applies pantry swaps for location', () {
      final r = recipe('a', [
        {'name': 'Ugu leaf', 'amount': 200, 'unit': 'g', 'aisle': 'produce', 'pantryId': 'nigeria-ugu', 'cost': {'uk': 1.0}},
      ], servings: 4);
      final ugu = PantryItem.fromJson({
        'id': 'nigeria-ugu',
        'name': 'Ugu Leaf',
        'originCountry': 'nigeria',
        'swaps': [
          {'location': 'uk', 'swapName': 'Baby spinach', 'shop': 'Tesco', 'aisle': 'Veg', 'price': 1.2, 'currency': 'GBP', 'authenticity': 90, 'note': ''},
        ],
      });
      final uk = ShoppingListBuilder.build(
          inputs: [ShoppingRecipeInput(r, 8)], location: 'uk', pantry: {'nigeria-ugu': ugu});
      expect(uk['produce']!.single.name, 'Baby spinach');
      expect(uk['produce']!.single.amounts['g'], 400);
      expect(uk['produce']!.single.cost, 2.0);
      // In Nigeria the original is used.
      final ng = ShoppingListBuilder.build(
          inputs: [ShoppingRecipeInput(r, 4)], location: 'ng', pantry: {'nigeria-ugu': ugu});
      expect(ng['produce']!.single.name, 'Ugu leaf');
    });
  });

  group('Units', () {
    test('cups + milk tin for West African measures', () {
      final rice = Ingredient.fromJson({'name': 'Rice', 'amount': 400, 'unit': 'g', 'gPerCup': 200});
      final (a, b) = formatIngredientAmount(rice, 1, MeasurementSystem.cups);
      expect(a, '2 cups');
      expect(b, contains('milk tin'));
      final (g, _) = formatIngredientAmount(rice, 1, MeasurementSystem.grams);
      expect(g, '400 g');
    });
    test('money', () {
      expect(formatMoney(1234.5, 'ng'), '₦1,235');
      expect(formatMoney(3.5, 'uk'), '£3.50');
    });
  });

  group('Unlimited content + search', () {
    for (final n in [6, 20, 100]) {
      test('$n signature recipes all appear through pagination', () async {
        final repo = repoWith(n, catalogFoods: 30);
        final all = <Recipe>[];
        Object? cursor;
        var more = true;
        while (more) {
          final p = await repo.recipes(const RecipeQuery(countryId: 'nigeria'), cursor: cursor, limit: 7);
          all.addAll(p.items);
          cursor = p.cursor;
          more = p.hasMore;
        }
        expect(all.length, n + 30);
        expect(all.take(n).every((r) => r.isSignature), isTrue);
        expect(all.map((r) => r.id).toSet().length, all.length);
      });
    }

    test('filters: signature / community / with video / quick', () async {
      final repo = repoWith(10, catalogFoods: 5);
      Future<int> count(RecipeFilter f) async =>
          (await repo.recipes(RecipeQuery(countryId: 'nigeria', filter: f), limit: 1000)).items.length;
      expect(await count(RecipeFilter.signature), 10);
      expect(await count(RecipeFilter.community), 5);
      expect(await count(RecipeFilter.withVideo), 1);
      expect(await count(RecipeFilter.quick), 5 + 5); // even signatures (20 min) + community (25 min)
    });

    test('search finds community dishes and other countries', () async {
      final repo = repoWith(5, catalogFoods: 3);
      final banga = await repo.recipes(const RecipeQuery(countryId: 'nigeria', search: 'banga'));
      expect(banga.items.single.title, 'Banga Soup');
      expect(banga.items.single.type, RecipeType.community);
      expect(banga.items.single.steps.first.timerSec, 900);
      final tacosHere = await repo.recipes(const RecipeQuery(countryId: 'nigeria', search: 'tacos'));
      expect(tacosHere.items, isEmpty);
      final tacosAnywhere = await repo.recipes(const RecipeQuery(search: 'tacos'));
      expect(tacosAnywhere.items.first.countryId, 'mexico');
    });

    test('video fields: present ⇒ hasVideo, absent ⇒ null', () async {
      final repo = repoWith(2);
      final withVideo = await repo.recipe('nigeria-dish-0');
      final without = await repo.recipe('nigeria-dish-1');
      expect(withVideo!.hasVideo, isTrue);
      expect(withVideo.video!.thumbnailUrl, contains('abcdefghijk'));
      expect(without!.hasVideo, isFalse);
      expect(VideoInfo.fromJson({'youtubeVideoId': ''}), isNull);
    });
  });

  group('Text / parsing', () {
    test('timer parsing', () {
      expect(parseTimerSec('Simmer for 15–20 minutes'), 900);
      expect(parseTimerSec('Bake 1 hour'), 3600);
      expect(parseTimerSec('Stir well'), 0);
    });
    test('pantry question parsing', () {
      final q = PantryQuery.parse('Where do I find Scotch Bonnet in London?');
      expect(q.ingredient, 'scotch bonnet');
      expect(q.location, 'uk');
      expect(PantryQuery.parse('ugu leaf in Houston').location, 'us');
    });
    test('similarity ranks closest', () {
      expect(similarity('banga soup', 'egusi soup'), greaterThan(similarity('banga soup', 'jollof rice')));
      expect(matchScore('jollof', ['Jollof Rice']), greaterThan(0.9));
    });
    test('voice commands', () {
      expect(VoiceCommandService.parse('okay next please'), VoiceCommand.next);
      expect(VoiceCommandService.parse('go back'), VoiceCommand.back);
      expect(VoiceCommandService.parse('hello'), isNull);
    });
  });

  group('Cook session timers', () {
    test('timer is wall-clock anchored, fires alerts, +2 min, survives restore', () async {
      var now = DateTime(2026, 1, 1, 12);
      final prefs = await SharedPreferences.getInstance();
      final r = recipe('nigeria-x', [], steps: [
        {'order': 1, 'instruction': 'Fry', 'timerSec': 600, 'alerts': [{'atSec': 300, 'message': 'Add thyme now'}]},
        {'order': 2, 'instruction': 'Serve', 'timerSec': 0},
      ]);
      final s = CookSessionProvider(prefs, clock: () => now);
      final events = <CookEvent>[];
      s.events.listen(events.add);
      s.start(r, chef: false);
      expect(s.currentTimer!.status, TimerStatus.running); // auto-started

      // "Screen locked" for 5 minutes: no ticks happened, time still moved on.
      now = now.add(const Duration(minutes: 5, seconds: 1));
      s.tick();
      await Future<void>.delayed(Duration.zero);
      expect(events.whereType<AlertEvent>().length, 1);
      expect((s.currentTimer!.remainingMs(now) / 1000).round(), 299);

      s.addTime(0, 120);
      expect((s.currentTimer!.remainingMs(now) / 1000).round(), 419);

      // App killed + restored.
      final restored = CookSessionProvider(prefs, clock: () => now);
      expect(await restored.restore((id) async => r), isTrue);
      expect((restored.timers[0]!.remainingMs(now) / 1000).round(), 419);
      expect(restored.timers[0]!.firedAlerts, {0});

      now = now.add(const Duration(minutes: 8));
      s.tick();
      await Future<void>.delayed(Duration.zero);
      expect(events.whereType<TimerDoneEvent>().length, 1);
      s.dispose();
      restored.dispose();
    });
  });

  group('Photo check', () {
    final r = recipe('x', []);
    test('needs more time while the timer is mostly left', () {
      expect(
        HeuristicPhotoCheckService.decide(const {'lightness': .5}, PhotoCheckContext(recipe: r, stepIndex: 0, timerRemainingFraction: .8)),
        PhotoVerdict.needsMoreTime,
      );
    });
    test('pale, flat image needs more colour', () {
      final m = {'lightness': .5, 'saturation': .1, 'contrast': .2, 'browning': .0, 'glare': .0};
      expect(HeuristicPhotoCheckService.decide(m, PhotoCheckContext(recipe: r, stepIndex: 0)), PhotoVerdict.needsMoreColour);
    });
  });
}
