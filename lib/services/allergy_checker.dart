import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/text_utils.dart';
import '../models/allergy.dart';
import '../models/recipe.dart';
import 'allergen_rules.dart';
import 'firebase_bootstrap.dart';
import 'ondevice_vision_stub.dart' if (dart.library.js_interop) 'ondevice_vision_web.dart' as ondevice;

class AllergyProfile {
  const AllergyProfile({this.allergens = const {}, this.custom = const [], this.severity = AllergySeverity.severe});
  final Set<Allergen> allergens;
  final List<String> custom;
  final AllergySeverity severity;

  bool get isEmpty => allergens.isEmpty && custom.isEmpty;
  bool get strict => severity == AllergySeverity.anaphylaxis;
}

typedef AssetReader = Future<String> Function(String path);

/// Check My Allergies: what is this dish → every likely ingredient (incl. hidden) →
/// cross-check with the user's allergies → SAFE / CHECK CAREFULLY / NOT SAFE.
///
/// Sources, best first: an IFOOD recipe (exact ingredient list) · Claude vision/text via
/// the `vision` Cloud Function (mode "allergy") · IFOOD's dish knowledge base
/// (assets/data/allergy_dishes.json) · the dish name itself. Photos are recognised on the
/// device when the cloud is not connected.
class AllergyChecker {
  AllergyChecker({required this.allRecipes, AssetReader? reader}) : _read = reader ?? rootBundle.loadString;

  final Future<List<Recipe>> Function() allRecipes;
  final AssetReader _read;
  List<Map<String, dynamic>>? _dishes;

  Future<List<Map<String, dynamic>>> _db() async {
    if (_dishes != null) return _dishes!;
    try {
      final j = jsonDecode(await _read('assets/data/allergy_dishes.json')) as Map;
      return _dishes = (j['dishes'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return _dishes = const [];
    }
  }

  static Confidence _conf(Object? v) => switch ('$v') { 'high' => Confidence.high, 'low' => Confidence.low, _ => Confidence.medium };

  static PredictedIngredient ingredient(String name, Confidence c, {String note = ''}) {
    final (contains, may) = allergensOf(name, note: note);
    return PredictedIngredient(name: name, confidence: c, contains: contains, mayContain: may, note: note);
  }

  /// Ingredients of an IFOOD recipe (listed = high, optional = low).
  static List<PredictedIngredient> fromRecipe(Recipe r) => [
        for (final i in r.ingredients) ingredient(i.name, i.optional ? Confidence.low : Confidence.high),
      ];

  /// Finds what we know about a dish name: (title, ingredients, known).
  Future<(String, List<PredictedIngredient>, bool)> knowledge(String name) async {
    final q = normalize(name);
    final db = await _db();
    Map<String, dynamic>? exact;
    for (final d in db) {
      final names = [d['name'], ...(d['aliases'] as List? ?? const [])].map((e) => normalize('$e'));
      if (names.contains(q)) {
        exact = d;
        break;
      }
    }
    List<PredictedIngredient> fromDb(Map<String, dynamic> d) => [
          for (final i in (d['ingredients'] as List)) ingredient('${(i as List)[0]}', _conf(i[1]), note: '${i[2]}'),
        ];
    if (exact != null) return ('${exact['name']}', fromDb(exact), true);

    // An IFOOD Signature recipe with this name.
    final recipes = (await allRecipes()).where((r) => !r.isDrink).toList();
    Recipe? best;
    var bestScore = 0.0;
    for (final r in recipes) {
      final s = similarity(q, r.title);
      if (s > bestScore) (best, bestScore) = (r, s);
    }
    if (best != null && bestScore >= 0.85) return (best.title, fromRecipe(best), true);

    // Close match in the dish list.
    Map<String, dynamic>? near;
    var nearScore = 0.0;
    for (final d in db) {
      for (final n in [d['name'], ...(d['aliases'] as List? ?? const [])]) {
        final s = similarity(q, '$n');
        if (s > nearScore) (near, nearScore) = (d, s);
      }
    }
    if (near != null && nearScore >= 0.8) return ('${near['name']}', fromDb(near), true);

    // Unknown dish: infer from the words in its name.
    return (titleCase(name.trim()), inferFromName(name), false);
  }

  static const _categoryHints = <String, String>{
    'curry': 'Curry powder',
    'stew': 'Stock cube',
    'soup': 'Stock cube',
    'jollof': 'Stock cube',
    'sauce': 'Sauce (unknown recipe)',
    'salad': 'Dressing',
    'fried': 'Batter or flour coating',
    'crispy': 'Batter or flour coating',
    'sandwich': 'Bread (wheat)',
    'burger': 'Bun (wheat)',
    'toast': 'Bread (wheat)',
    'cake': 'Cake (flour, eggs, butter)',
    'pie': 'Pastry (wheat, butter)',
    'creamy': 'Cream',
    'cheesy': 'Cheese',
    'pasta': 'Pasta (wheat)',
    'noodle': 'Noodles (wheat)',
  };

  static List<PredictedIngredient> inferFromName(String name) {
    final n = normalize(name);
    final out = <PredictedIngredient>[ingredient(titleCase(name.trim()), Confidence.medium, note: 'from the dish name')];
    _categoryHints.forEach((k, v) {
      if (n.contains(k)) out.add(ingredient(v, k == 'creamy' || k == 'pasta' || k == 'cheesy' ? Confidence.high : Confidence.medium));
    });
    return out;
  }

  /// Runs the full check.
  Future<AllergyResult> check({String? name, Uint8List? photo, Recipe? recipe, required AllergyProfile profile, String lang = 'en'}) async {
    if (recipe != null) {
      return evaluate(dish: recipe.title, dishConfidence: 1, ingredients: fromRecipe(recipe), profile: profile, known: true);
    }
    final typed = (name ?? '').trim();

    // Cloud: Claude reads the photo and/or name.
    final cloud = await _cloud(typed, photo, lang);
    if (cloud != null) {
      return evaluate(profile: profile, fromCloud: true, known: true, dish: cloud.$1, dishConfidence: cloud.$2, ingredients: cloud.$3,
          photoUnsure: photo != null && typed.isEmpty && cloud.$2 < 0.6);
    }

    // On-device: recognise the photo, then use dish knowledge.
    var guesses = <(String, double)>[];
    if (photo != null) {
      guesses = await ondevice.classifyDish('data:${_mime(photo)};base64,${base64Encode(photo)}') ?? const [];
    }
    String? dishName = typed.isNotEmpty ? typed : (guesses.isNotEmpty && guesses.first.$2 >= 0.2 ? guesses.first.$1 : null);
    if (dishName == null) {
      return evaluate(dish: '', dishConfidence: 0, ingredients: const [], profile: profile, known: false, photoUnsure: true, guesses: guesses);
    }
    final (title, ings, known) = await knowledge(dishName);
    final conf = typed.isNotEmpty ? (known ? 0.95 : 0.6) : guesses.first.$2;
    final photoUnsure = typed.isEmpty && conf < 0.6;
    return evaluate(dish: title, dishConfidence: conf, ingredients: ings, profile: profile, known: known, photoUnsure: photoUnsure, guesses: guesses);
  }

  static String _mime(Uint8List b) => b.length > 4 && b[0] == 0x89 && b[1] == 0x50 ? 'image/png' : 'image/jpeg';

  Future<(String, double, List<PredictedIngredient>)?> _cloud(String name, Uint8List? photo, String lang) async {
    if (!FirebaseBootstrap.ready || (name.isEmpty && photo == null)) return null;
    try {
      final res = await FirebaseFunctions.instance
          .httpsCallable('vision', options: HttpsCallableOptions(timeout: const Duration(seconds: 90)))
          .call({
        'mode': 'allergy',
        'dishName': name,
        'imageBase64': photo == null ? null : base64Encode(photo),
        'mediaType': photo == null ? null : _mime(photo),
        'language': lang,
      });
      final m = Map<String, dynamic>.from(res.data as Map);
      final ings = <PredictedIngredient>[];
      for (final e in (m['ingredients'] as List? ?? const []).whereType<Map>()) {
        final rule = ingredient('${e['name']}', _conf(e['confidence']), note: '${e['note'] ?? ''}');
        ings.add(PredictedIngredient(
          name: rule.name,
          confidence: rule.confidence,
          note: rule.note,
          // Union of the model's view and IFOOD's rules — never fewer warnings.
          contains: {...rule.contains, ...((e['contains'] as List? ?? const []).map((x) => Allergen.parse('$x')).whereType<Allergen>())},
          mayContain: {...rule.mayContain, ...((e['mayContain'] as List? ?? const []).map((x) => Allergen.parse('$x')).whereType<Allergen>())},
        ));
      }
      if (ings.isEmpty) return null;
      return ('${m['dish'] ?? name}', ((m['dishConfidence'] as num?) ?? 0.5).toDouble().clamp(0.0, 1.0), ings);
    } catch (e) {
      debugPrint('Cloud allergy check unavailable: $e');
      return null;
    }
  }

  /// Pure cross-check (unit-tested).
  static AllergyResult evaluate({
    required String dish,
    required double dishConfidence,
    required List<PredictedIngredient> ingredients,
    required AllergyProfile profile,
    required bool known,
    bool photoUnsure = false,
    bool fromCloud = false,
    List<(String, double)> guesses = const [],
  }) {
    final danger = <AllergyFinding>[];
    final hidden = <AllergyFinding>[];
    final safe = <PredictedIngredient>[];
    final customs = profile.custom.map((c) => normalize(c)).where((c) => c.length > 1).toList();
    for (final i in ingredients) {
      var flagged = false;
      for (final a in profile.allergens) {
        if (i.contains.contains(a)) {
          (i.confidence == Confidence.high ? danger : hidden)
              .add(AllergyFinding(ingredient: i, allergen: a, label: a.l10nKey, danger: i.confidence == Confidence.high));
          flagged = true;
        } else if (i.mayContain.contains(a)) {
          hidden.add(AllergyFinding(ingredient: i, allergen: a, label: a.l10nKey, danger: false));
          flagged = true;
        }
      }
      final text = normalize('${i.name} ${i.note}');
      for (final c in customs) {
        if (RegExp('\\b${RegExp.escape(c)}').hasMatch(text)) {
          (i.confidence == Confidence.high ? danger : hidden)
              .add(AllergyFinding(ingredient: i, custom: titleCase(c), label: titleCase(c), danger: i.confidence == Confidence.high));
          flagged = true;
        }
      }
      if (!flagged) safe.add(i);
    }
    var verdict = danger.isNotEmpty
        ? AllergyVerdict.unsafe
        : (hidden.isNotEmpty || !known || photoUnsure || ingredients.isEmpty ? AllergyVerdict.careful : AllergyVerdict.safe);
    var strict = false;
    if (profile.strict && verdict == AllergyVerdict.careful) {
      verdict = AllergyVerdict.unsafe;
      strict = true;
    }
    return AllergyResult(
      dish: dish,
      dishConfidence: dishConfidence,
      ingredients: ingredients,
      verdict: verdict,
      danger: danger,
      hidden: hidden,
      safe: safe,
      knownDish: known,
      photoUnsure: photoUnsure,
      strictApplied: strict,
      fromCloud: fromCloud,
      photoGuesses: guesses,
    );
  }

  /// For other features: allergens of this recipe that hit the user
  /// (definite = listed ingredient; possible = may contain).
  static ({Set<String> definite, Set<String> possible}) recipeHits(Recipe r, AllergyProfile p) {
    final res = evaluate(dish: r.title, dishConfidence: 1, ingredients: fromRecipe(r), profile: p, known: true);
    String key(AllergyFinding f) => f.allergen?.l10nKey ?? 'custom:${f.custom}';
    return (definite: res.danger.map(key).toSet(), possible: res.hidden.map(key).toSet());
  }
}
