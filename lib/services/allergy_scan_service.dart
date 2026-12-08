import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/text_utils.dart';
import '../models/allergy.dart';
import '../models/recipe.dart';
import 'allergy_checker.dart';
import 'cloud.dart';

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
    this.clues = '',
    this.alternatives = const [],
    this.ingredients = const [],
    this.fromAi = false,
    this.fromDatabase = false,
  });
  final bool isFood;
  final String dishGuess;

  /// 0-100.
  final int confidence;
  final String clues;
  final List<String> alternatives;

  /// Only filled when the AI is sure (≥90%).
  final List<String> ingredients;
  final bool fromAi, fromDatabase;

  bool get sure => isFood && dishGuess.isNotEmpty && confidence >= AllergyScanService.sureAt && ingredients.isNotEmpty;

  /// The AI could not run (no key, offline or too slow): ask for the name straight away.
  static const none = FirstScan(isFood: true, dishGuess: '', confidence: 0);

  Map<String, dynamic> toJson() => {
        'isFood': isFood, 'dish': dishGuess, 'confidence': confidence, 'clues': clues,
        'alternatives': alternatives, 'ingredients': ingredients, 'db': fromDatabase,
      };
  static FirstScan fromJson(Map m) => FirstScan(
        isFood: m['isFood'] != false,
        dishGuess: '${m['dish'] ?? ''}',
        confidence: ((m['confidence'] as num?) ?? 0).round().clamp(0, 100),
        clues: '${m['clues'] ?? ''}',
        alternatives: [for (final a in (m['alternatives'] as List? ?? const [])) '$a'],
        ingredients: [for (final i in (m['ingredients'] as List? ?? const [])) '$i'],
        fromAi: true,
        fromDatabase: m['db'] == true || m['source'] == 'database',
      );
}

/// The identified dish and its ingredients.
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

/// Check My Allergies — two equal ways in:
/// • TYPE FOOD NAME: on-device cache → IFOOD's dish database (Supabase) → the AI writes the
///   ingredient list once and saves it. No photo needed, never guessed from a photo.
/// • SCAN PHOTO: the fast AI names the dish (one name + confidence). ≥90% → ingredients from
///   the database; otherwise we ask for the name. Same photo twice = instant (cached).
/// Every AI call gives up after 8 seconds and falls back to asking / the database.
class AllergyScanService {
  AllergyScanService({required this.allRecipes, this.prefs});
  final Future<List<Recipe>> Function() allRecipes;
  SharedPreferences? prefs;

  static const sureAt = 90;
  static const aiTimeout = Duration(seconds: 8);

  /// null = not tried yet; false = the AI isn't set up (no key) — don't keep trying this session.
  static bool? aiAvailable;

  static String _mime(Uint8List b) => b.length > 4 && b[0] == 0x89 && b[1] == 0x50 ? 'image/png' : 'image/jpeg';

  /// Photos are sent at most 1024 px / ~500 KB (the picker already resizes; this is the safety net).
  static Future<Uint8List> shrink(Uint8List bytes) async {
    if (bytes.length <= 500 * 1024) return bytes;
    try {
      final im = img.decodeImage(bytes);
      if (im == null) return bytes;
      final w = im.width >= im.height ? 1024 : null;
      final small = (im.width > 1024 || im.height > 1024) ? img.copyResize(im, width: w, height: w == null ? 1024 : null) : im;
      for (final q in [70, 55, 40]) {
        final out = Uint8List.fromList(img.encodeJpg(small, quality: q));
        if (out.length <= 500 * 1024 || q == 40) return out;
      }
    } catch (_) {}
    return bytes;
  }

  Future<Map<String, dynamic>?> _ai(Map<String, dynamic> body) async {
    if (aiAvailable == false || !Cloud.ready) return null;
    try {
      await Cloud.ensureSession().timeout(const Duration(seconds: 3));
      final r = await Cloud.invoke('allergy-scan', body).timeout(aiTimeout);
      if (r.status == 503 || r.status == 404) aiAvailable = false;
      if (r.status == 200 && r.data != null && r.data!['error'] == null) {
        aiAvailable = true;
        return r.data;
      }
    } on TimeoutException {
      debugPrint('allergy-scan: AI took longer than ${aiTimeout.inSeconds}s');
    } catch (e) {
      debugPrint('allergy-scan failed: $e');
    }
    return null;
  }

  // ---------------------------------------------------------------- caches
  static String _photoKey(Uint8List b) => 'scan_photo_${sha1.convert(b)}';
  static String _nameKey(String n) => 'scan_dish_${normalize(n)}';

  FirstScan? _cachedPhoto(Uint8List b) {
    final raw = prefs?.getString(_photoKey(b));
    return raw == null ? null : FirstScan.fromJson(jsonDecode(raw) as Map);
  }

  (String, List<String>, bool)? _cachedDish(String name) {
    final raw = prefs?.getString(_nameKey(name));
    if (raw == null) return null;
    final m = jsonDecode(raw) as Map;
    return ('${m['dish']}', [for (final i in m['ingredients'] as List) '$i'], m['db'] == true);
  }

  void _remember(String name, String dish, List<String> ings, bool db) {
    if (ings.isEmpty) return;
    final v = jsonEncode({'dish': dish, 'ingredients': ings, 'db': db});
    prefs?.setString(_nameKey(name), v);
    prefs?.setString(_nameKey(dish), v);
  }

  // ---------------------------------------------------------------- photo
  Future<FirstScan> scanPhoto(Uint8List photo) async {
    final cached = _cachedPhoto(photo);
    if (cached != null) return cached;
    final ai = await _ai({'mode': 'identify', 'imageBase64': base64Encode(photo), 'mediaType': _mime(photo)});
    if (ai == null) return FirstScan.none;
    final s = FirstScan.fromJson(ai);
    prefs?.setString(_photoKey(photo), jsonEncode({...s.toJson(), 'db': ai['source'] == 'database'}));
    if (s.sure) _remember(s.dishGuess, s.dishGuess, s.ingredients, s.fromDatabase);
    return s;
  }

  IdentifiedDish fromPhoto(FirstScan s) => IdentifiedDish(
        dish: s.dishGuess,
        confidence: s.confidence,
        ingredients: [for (final i in s.ingredients) ScanIngredient(name: i)],
        basis: 'photo_ingredients',
        fromAi: true,
        fromDatabase: s.fromDatabase,
        matchNote: s.clues,
      );

  // ---------------------------------------------------------------- name
  /// Ingredients for a dish NAME (the photo, if any, is only used to double-check the name).
  Future<IdentifiedDish> byName(String name, {Uint8List? photo, FirstScan? first}) async {
    // 1. This phone has looked it up before: instant.
    var hit = _cachedDish(name);
    var fromAi = false;
    int? visual;
    var note = '';
    // 2. IFOOD's dish database.
    hit ??= await _database(name);
    // 3. Not there: the AI writes it once (and saves it for everyone).
    if (hit == null || photo != null && aiAvailable != false) {
      final ai = await _ai({
        'mode': 'ingredients',
        'name': name,
        if (photo != null) 'imageBase64': base64Encode(photo),
        if (photo != null) 'mediaType': _mime(photo),
      });
      if (ai != null) {
        visual = (ai['visualMatch'] as num?)?.round();
        note = '${ai['matchNote'] ?? ''}';
        final ings = [for (final i in (ai['ingredients'] as List? ?? const [])) '$i'];
        if (hit == null && ings.isNotEmpty) {
          hit = ('${ai['dish'] ?? name}', ings, ai['source'] == 'database');
          fromAi = ai['source'] != 'database';
        }
      }
    }
    // 4. Offline / no AI: the dish list inside the app.
    if (hit == null) {
      final (title, ings, known) = await AllergyChecker(allRecipes: allRecipes).knowledge(name);
      if (known) hit = (title, [for (final i in ings) i.name], true);
      if (!known) {
        return IdentifiedDish(
          dish: title,
          confidence: 50,
          nameMatch: 50,
          ingredientMatch: 40,
          ingredients: [for (final i in ings) ScanIngredient(name: i.name, confidence: i.confidence, note: i.note)],
          basis: 'name_ingredients',
        );
      }
    }
    final (dish, ings, db) = hit!;
    _remember(name, dish, ings, db || fromAi);
    final nameMatch = db || fromAi ? 100 : 90;
    // With a photo the AI also scores how well it matches the name.
    final conf = photo != null && visual != null ? (0.6 * nameMatch + 0.4 * visual).round() : nameMatch;
    return IdentifiedDish(
      dish: dish,
      confidence: conf,
      nameMatch: nameMatch,
      visualMatch: visual,
      ingredientMatch: 100,
      matchNote: note,
      ingredients: [for (final i in ings) ScanIngredient(name: i)],
      basis: photo != null && visual != null ? 'photo_name_ingredients' : 'name_ingredients',
      fromDatabase: db,
      fromAi: fromAi,
    );
  }

  Future<(String, List<String>, bool)?> _database(String name) async {
    if (!Cloud.ready) return null;
    try {
      final n = name.trim().toLowerCase();
      final q = Cloud.client.from('dish_ingredients');
      var rows = await q.select('dish_name, ingredients').contains('search_names', [n]).limit(1).timeout(const Duration(seconds: 4));
      if (rows.isEmpty) {
        final words = normalize(name).split(' ').where((w) => w.length > 2 && !const {'soup', 'stew', 'rice', 'with', 'and', 'the'}.contains(w)).toList()
          ..sort((a, b) => b.length.compareTo(a.length));
        if (words.isEmpty) return null;
        final like = await Cloud.client.from('dish_ingredients').select('dish_name, ingredients').ilike('dish_name', '%${words.first}%').limit(40).timeout(const Duration(seconds: 4));
        rows = like.where((r) => words.every((w) => normalize('${r['dish_name']}').contains(w))).toList()
          ..sort((a, b) => '${a['dish_name']}'.length.compareTo('${b['dish_name']}'.length));
      }
      if (rows.isEmpty) return null;
      return ('${rows.first['dish_name']}', [for (final i in rows.first['ingredients'] as List) '$i'], true);
    } catch (e) {
      debugPrint('dish_ingredients lookup failed: $e');
      return null;
    }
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
