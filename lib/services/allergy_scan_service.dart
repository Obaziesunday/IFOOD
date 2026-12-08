import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/text_utils.dart';
import '../models/allergy.dart';
import '../models/recipe.dart';
import 'allergy_checker.dart';
import 'cloud.dart';
import 'ondevice_vision_stub.dart' if (dart.library.js_interop) 'ondevice_vision_web.dart' as ondevice;

/// One ingredient the scan found. The allergy check runs on these, never on the photo.
class ScanIngredient {
  const ScanIngredient({required this.name, this.visible = false, this.confidence = Confidence.high, this.contains = const {}, this.mayContain = const {}, this.note = ''});
  final String name;

  /// Seen in the photo (vs. known to be in the dish).
  final bool visible;
  final Confidence confidence;
  final Set<Allergen> contains;
  final Set<Allergen> mayContain;
  final String note;

  static ScanIngredient fromJson(Map m) {
    Set<Allergen> set(Object? l) => {...(l as List? ?? const []).map((x) => Allergen.parse('$x')).whereType<Allergen>()};
    return ScanIngredient(
      name: '${m['name']}',
      visible: m['visible'] == true,
      confidence: switch ('${m['confidence']}') { 'low' => Confidence.low, 'medium' => Confidence.medium, _ => Confidence.high },
      contains: set(m['contains']),
      mayContain: set(m['mayContain']),
      note: '${m['note'] ?? ''}',
    );
  }

  /// IFOOD's allergen rules plus whatever the AI flagged — never fewer warnings.
  PredictedIngredient toPredicted() {
    final rule = AllergyChecker.ingredient(name, confidence, note: note);
    return PredictedIngredient(
      name: name,
      confidence: confidence,
      note: note,
      contains: {...rule.contains, ...contains},
      mayContain: {...rule.mayContain, ...mayContain}..removeAll({...rule.contains, ...contains}),
    );
  }
}

/// Stage 1: what the photo alone says.
class FirstScan {
  const FirstScan({
    required this.isFood,
    required this.dishGuess,
    required this.confidence,
    this.clues = const {},
    this.alternatives = const [],
    this.ingredients = const [],
    this.fromAi = false,
  });
  final bool isFood;
  final String dishGuess;

  /// 0-100.
  final int confidence;

  /// colour / texture / container / garnish.
  final Map<String, String> clues;
  final List<String> alternatives;
  final List<ScanIngredient> ingredients;
  final bool fromAi;

  bool get sure => isFood && dishGuess.isNotEmpty && confidence >= AllergyScanService.sureAt;
}

/// Stage 2 (photo + name), or a confident stage 1: the identified dish and its ingredients.
class IdentifiedDish {
  const IdentifiedDish({
    required this.dish,
    required this.confidence,
    required this.ingredients,
    required this.basis,
    this.nameMatch,
    this.visualMatch,
    this.ingredientMatch,
    this.matchNote = '',
    this.fromDatabase = false,
    this.fromAi = false,
  });
  final String dish;

  /// 0-100.
  final int confidence;
  final List<ScanIngredient> ingredients;

  /// What the accuracy is based on: 'photo_ingredients' | 'photo_name_ingredients' | 'name_ingredients' | 'recipe'.
  final String basis;
  final int? nameMatch, visualMatch, ingredientMatch;
  final String matchNote;
  final bool fromDatabase, fromAi;
}

/// Check My Allergies — scan flow:
/// 1. photo → dish guess + confidence (AI). ≥90% → straight to ingredients.
/// 2. <90% → ask the name → rescan the same photo with the name → ingredients.
/// 3. the user can remove wrong ingredients → allergies are checked against the ingredients.
class AllergyScanService {
  AllergyScanService({required this.allRecipes});
  final Future<List<Recipe>> Function() allRecipes;

  static const sureAt = 90;

  /// null = not tried yet; false = the AI function isn't set up (no key) or unreachable.
  static bool? aiAvailable;

  static String _mime(Uint8List b) => b.length > 4 && b[0] == 0x89 && b[1] == 0x50 ? 'image/png' : 'image/jpeg';

  Future<Map<String, dynamic>?> _ai(Map<String, dynamic> body) async {
    if (aiAvailable == false || !Cloud.ready) return null;
    await Cloud.ensureSession();
    final r = await Cloud.invoke('allergy-scan', body);
    if (r.status == 503 || r.status == 404 || r.status == 0) aiAvailable = false;
    if (r.status == 200 && r.data != null && r.data!['error'] == null) {
      aiAvailable = true;
      return r.data;
    }
    return null;
  }

  // ---------------------------------------------------------------- stage 1
  Future<FirstScan> firstScan(Uint8List photo, {String lang = 'en'}) async {
    final ai = await _ai({'stage': 1, 'imageBase64': base64Encode(photo), 'mediaType': _mime(photo), 'language': lang});
    if (ai != null) {
      return FirstScan(
        isFood: ai['isFood'] != false,
        dishGuess: '${ai['dbDish'] ?? ai['dishGuess'] ?? ''}',
        confidence: ((ai['confidence'] as num?) ?? 0).round().clamp(0, 100),
        clues: {for (final e in ((ai['visualClues'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
        alternatives: [for (final a in (ai['alternatives'] as List? ?? const [])) '${(a as Map)['name']}'],
        ingredients: [for (final i in (ai['ingredients'] as List? ?? const [])) ScanIngredient.fromJson(i as Map)],
        fromAi: true,
      );
    }
    // Without the AI: the small in-browser model. It rarely knows regional dishes,
    // so it nearly always hands over to "What is this food called?".
    final guesses = await ondevice.classifyDish('data:${_mime(photo)};base64,${base64Encode(photo)}') ?? const [];
    if (guesses.isEmpty) return const FirstScan(isFood: true, dishGuess: '', confidence: 0);
    return FirstScan(
      isFood: true,
      dishGuess: titleCase(guesses.first.$1),
      confidence: (guesses.first.$2 * 100).round().clamp(0, 100),
      alternatives: [for (final g in guesses.skip(1).take(3)) titleCase(g.$1)],
    );
  }

  /// The ingredients for a confident stage 1 (no name needed).
  Future<IdentifiedDish> fromFirstScan(FirstScan s) async {
    var ings = s.ingredients;
    var db = false;
    if (ings.isEmpty) {
      final k = await _knowledge(s.dishGuess);
      ings = k.$2;
      db = k.$3;
    }
    return IdentifiedDish(dish: s.dishGuess, confidence: s.confidence, ingredients: ings, basis: 'photo_ingredients', fromAi: s.fromAi, fromDatabase: db);
  }

  // ---------------------------------------------------------------- stage 2
  Future<IdentifiedDish> rescanWithName(String name, {Uint8List? photo, FirstScan? first, String lang = 'en'}) async {
    final ai = await _ai({
      'stage': 2,
      'name': name,
      'stage1Guess': ?first?.dishGuess,
      if (photo != null) 'imageBase64': base64Encode(photo),
      if (photo != null) 'mediaType': _mime(photo),
      'language': lang,
    });
    if (ai != null) {
      return IdentifiedDish(
        dish: '${ai['dish'] ?? titleCase(name)}',
        confidence: ((ai['confidence'] as num?) ?? 0).round().clamp(0, 100),
        nameMatch: (ai['nameMatch'] as num?)?.round(),
        visualMatch: photo == null ? null : (ai['visualMatch'] as num?)?.round(),
        ingredientMatch: (ai['ingredientMatch'] as num?)?.round(),
        matchNote: '${ai['matchNote'] ?? ''}',
        ingredients: [for (final i in (ai['ingredients'] as List? ?? const [])) ScanIngredient.fromJson(i as Map)],
        basis: photo == null ? 'name_ingredients' : 'photo_name_ingredients',
        fromDatabase: ai['ingredientSource'] == 'database',
        fromAi: true,
      );
    }
    // Without the AI: IFOOD's dish database (online, then the copy in the app).
    final (title, ings, known) = await _knowledge(name);
    final firstAgrees = first != null && first.dishGuess.isNotEmpty && similarity(normalize(first.dishGuess), normalize(title)) >= 0.8;
    final nameMatch = known ? 100 : 60;
    final ingMatch = known ? 100 : 50;
    final conf = photo != null && firstAgrees ? ((nameMatch + ingMatch + 100) / 3).round() : (0.7 * nameMatch + 0.3 * ingMatch).round();
    return IdentifiedDish(
      dish: title,
      confidence: conf,
      nameMatch: nameMatch,
      ingredientMatch: ingMatch,
      ingredients: ings,
      basis: 'name_ingredients',
      fromDatabase: known,
    );
  }

  /// IFOOD's own recipe (from a recipe page): exact ingredients.
  IdentifiedDish fromRecipe(Recipe r) => IdentifiedDish(
        dish: r.title,
        confidence: 100,
        basis: 'recipe',
        fromDatabase: true,
        ingredients: [
          for (final i in r.ingredients) ScanIngredient(name: i.name, confidence: i.optional ? Confidence.low : Confidence.high),
        ],
      );

  Future<(String, List<ScanIngredient>, bool)> _knowledge(String name) async {
    if (Cloud.ready) {
      try {
        final n = name.trim().toLowerCase();
        var rows = await Cloud.client.from('dish_ingredients').select('dish_name, ingredients').contains('search_names', [n]).limit(1);
        if (rows.isEmpty) {
          final words = normalize(name).split(' ').where((w) => w.length > 2 && !const {'soup', 'stew', 'rice', 'with', 'and', 'the'}.contains(w)).toList()
            ..sort((a, b) => b.length.compareTo(a.length));
          final key = words.isEmpty ? normalize(name) : words.first;
          final like = await Cloud.client.from('dish_ingredients').select('dish_name, ingredients').ilike('dish_name', '%$key%').limit(40);
          final all = like.where((r) => words.every((w) => normalize('${r['dish_name']}').contains(w))).toList();
          rows = (all.isEmpty ? like : all)..sort((a, b) => '${a['dish_name']}'.length.compareTo('${b['dish_name']}'.length));
        }
        if (rows.isNotEmpty) {
          return ('${rows.first['dish_name']}', [for (final i in rows.first['ingredients'] as List) ScanIngredient(name: '$i')], true);
        }
      } catch (e) {
        debugPrint('dish_ingredients lookup failed: $e');
      }
    }
    final (title, ings, known) = await AllergyChecker(allRecipes: allRecipes).knowledge(name);
    return (title, [for (final i in ings) ScanIngredient(name: i.name, confidence: i.confidence, note: i.note)], known);
  }

  // ---------------------------------------------------------------- stage 3
  /// Allergy check from the INGREDIENTS (after the user removed wrong ones).
  static AllergyResult check(IdentifiedDish d, List<ScanIngredient> ingredients, AllergyProfile profile) {
    // Severity is shown as advice; the colour always follows the ingredients
    // (red = contains, yellow = may hide it, green = not found).
    final lenient = AllergyProfile(allergens: profile.allergens, custom: profile.custom, severity: AllergySeverity.severe);
    return AllergyChecker.evaluate(
      dish: d.dish,
      dishConfidence: d.confidence / 100,
      ingredients: [for (final i in ingredients) i.toPredicted()],
      profile: lenient,
      known: true,
      fromCloud: d.fromAi,
    );
  }
}

/// Every scan is logged to `allergy_scans` (also when the user leaves before the end).
class AllergyScanLog {
  AllergyScanLog() : id = Cloud.newId();
  final String id;
  final Map<String, dynamic> _row = {};
  String? _photoPath;
  bool finished = false;

  /// Something was scanned or typed (an untouched screen is not logged as a cancelled scan).
  bool get started => _row.isNotEmpty;

  Future<void> photo(Uint8List bytes) async {
    try {
      _photoPath = await Cloud.upload('scan-photos', '$id.${bytes.length > 4 && bytes[0] == 0x89 ? 'png' : 'jpg'}', bytes);
      if (_photoPath != null) await save({'photo_url': _photoPath});
    } catch (_) {}
  }

  Future<void> save(Map<String, dynamic> fields) async {
    _row.addAll(fields);
    if (!Cloud.ready || Cloud.uid == null) return;
    try {
      await Cloud.client.from('allergy_scans').upsert({'id': id, ..._row});
    } catch (e) {
      debugPrint('allergy_scans log failed: $e');
    }
  }
}
