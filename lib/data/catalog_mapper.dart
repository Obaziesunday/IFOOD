import '../core/text_utils.dart';
import '../models/recipe.dart';

/// Converts a dish from assets/data/dishes.json (built by tool/build_dishes.py) into a [Recipe].
/// Only the country's flagship dish is a Signature recipe.
Recipe communityFromCatalog(String countryId, Map<String, dynamic> e, {required bool drink}) {
  final name = '${e['name']}';
  final slug = slugify(name);
  final prep = (e['prepMin'] as num?)?.toInt() ?? 0;
  final cook = (e['cookMin'] as num?)?.toInt() ?? 0;
  final tags = <String>{...((e['tags'] as List?) ?? const []).map((t) => '$t')};
  if (prep + cook > 0 && prep + cook <= 30) tags.add('quick');
  final category = drink ? 'drink' : '${e['category'] ?? 'main'}';
  final steps = <Map<String, dynamic>>[];
  final rawSteps = (e['steps'] as List?) ?? const [];
  for (var i = 0; i < rawSteps.length; i++) {
    final text = '${rawSteps[i]}';
    steps.add({'order': i + 1, 'instruction': text, 'chefInstruction': text, 'timerSec': parseTimerSec(text), 'tip': ''});
  }
  return Recipe.fromJson({
    'id': e['id'] ?? '$countryId-${drink ? 'cd' : 'c'}-$slug',
    'countryId': countryId,
    'title': name,
    'slug': slug,
    'emoji': drink ? (e['isHot'] == true ? '☕' : '🥤') : emojiForCategory(category),
    'difficulty': e['difficulty'] ?? 'beginner',
    'prepMin': prep,
    'cookMin': cook,
    'servings': e['servings'] ?? 2,
    'story': e['description'] ?? '',
    'description': e['description'] ?? '',
    'type': e['signature'] == true ? 'signature' : 'community',
    'kind': drink ? 'drink' : 'food',
    'category': category,
    'tags': tags.toList(),
    'aliases': e['aliases'] ?? const [],
    'spiceLevel': e['spiceLevel'] ?? (tags.contains('spicy') ? 3 : 0),
    'ingredients': [
      for (final ing in (e['ingredients'] as List? ?? const []))
        {...Map<String, dynamic>.from(ing as Map), 'key': slugify('${(ing)['name']}')}
    ],
    'steps': steps,
    'nutrition': {'kcal': e['kcalPerServing'] ?? 0},
    'isHot': e['isHot'] == true,
    'isAlcoholFree': true,
    'imageUrl': e['imageUrl'] ?? '',
    'imageCredit': e['imageCredit'] ?? '',
    'imageSource': e['imageSource'] ?? '',
    ...Map<String, dynamic>.from(e['video'] as Map? ?? const {}),
  });
}

final _timeRe = RegExp(
    r'(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*(\d+(?:\.\d+)?))?\s*(hours?|hrs?|minutes?|mins?|seconds?|secs?)\b',
    caseSensitive: false);

/// Pulls the first duration out of free text ("simmer for 15–20 minutes" → 900).
int parseTimerSec(String text) {
  final m = _timeRe.firstMatch(text);
  if (m == null) return 0;
  final v = double.parse(m.group(1)!);
  final u = m.group(3)!.toLowerCase();
  final mult = u.startsWith('h') ? 3600 : (u.startsWith('s') ? 1 : 60);
  final sec = (v * mult).round();
  return sec > 0 && sec <= 48 * 3600 ? sec : 0;
}

String emojiForCategory(String c) => switch (c) {
      'soup' => '🍲',
      'stew' => '🥘',
      'rice' => '🍚',
      'side' => '🥗',
      'snack' => '🥟',
      'street' => '🌮',
      'breakfast' => '🍳',
      'dessert' => '🍰',
      'salad' => '🥗',
      'bread' => '🫓',
      'drink' => '🥤',
      _ => '🍛',
    };
