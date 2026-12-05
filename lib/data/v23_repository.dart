import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/text_utils.dart';
import '../models/family_recipe.dart';
import '../models/page.dart';
import '../models/store.dart';
import '../services/firebase_bootstrap.dart';

/// Pages a local list with an integer offset cursor (same contract as Firestore pages).
PageResult<T> pageOf<T>(List<T> all, Object? cursor, int limit) {
  final start = cursor is int ? cursor : 0;
  final end = (start + limit).clamp(0, all.length);
  return PageResult(items: all.sublist(start.clamp(0, all.length), end), cursor: end, hasMore: end < all.length);
}

/// Runs a Firestore page query: `limit` + `startAfterDocument`.
Future<PageResult<T>> firestorePage<T>(
  Query<Map<String, dynamic>> q,
  T Function(Map<String, dynamic> data, String id) map, {
  Object? cursor,
  int limit = kPageSize,
}) async {
  var query = q.limit(limit);
  if (cursor is DocumentSnapshot) query = query.startAfterDocument(cursor);
  final snap = await query.get();
  return PageResult(
    items: [for (final d in snap.docs) map(d.data(), d.id)],
    cursor: snap.docs.isEmpty ? cursor : snap.docs.last,
    hasMore: snap.docs.length == limit,
  );
}

/// family_recipes / voice_captures / recipe_versions.
/// Every recipe is kept on the device too, so Grandma Mode works offline.
class FamilyRecipeRepository {
  FamilyRecipeRepository(this._prefs);
  final SharedPreferences _prefs;
  FirebaseFirestore? get _db => FirebaseBootstrap.ready ? FirebaseFirestore.instance : null;

  List<FamilyRecipe> local() => (jsonDecode(_prefs.getString('family_recipes') ?? '[]') as List)
      .whereType<Map>()
      .map(FamilyRecipe.fromJson)
      .toList()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  void _saveLocal(List<FamilyRecipe> all) =>
      _prefs.setString('family_recipes', jsonEncode(all.map((e) => e.toJson()).toList()));

  Future<void> save(FamilyRecipe r) async {
    final all = local()..removeWhere((x) => x.id == r.id);
    _saveLocal([r, ...all]);
    await _db?.collection('family_recipes').doc(r.id).set(r.toJson()).catchError((_) {});
  }

  Future<void> delete(String id) async {
    _saveLocal(local()..removeWhere((x) => x.id == id));
    await _db?.collection('family_recipes').doc(id).delete().catchError((_) {});
  }

  /// My recipes (all privacy levels), newest first.
  Future<PageResult<FamilyRecipe>> mine(String? uid, {Object? cursor, int limit = kPageSize}) async {
    final db = _db;
    if (db != null && uid != null && !uid.startsWith('local-')) {
      try {
        return await firestorePage(
          db.collection('family_recipes').where('ownerId', isEqualTo: uid).orderBy('updatedAt', descending: true),
          (d, id) => FamilyRecipe.fromJson({...d, 'id': id}),
          cursor: cursor,
          limit: limit,
        );
      } catch (_) {}
    }
    return pageOf(local(), cursor, limit);
  }

  /// Community recipes for a country ("Family Recipes" on Country Detail).
  /// Private and family-only recipes are never returned.
  Future<PageResult<FamilyRecipe>> community(String countryId, {Object? cursor, int limit = kPageSize}) async {
    final db = _db;
    if (db != null && cursor is! int) {
      try {
        return await firestorePage(
          db
              .collection('family_recipes')
              .where('privacy', isEqualTo: 'community')
              .where('countryId', isEqualTo: countryId)
              .orderBy('updatedAt', descending: true),
          (d, id) => FamilyRecipe.fromJson({...d, 'id': id}),
          cursor: cursor,
          limit: limit,
        );
      } catch (_) {}
    }
    final mineShared = local().where((r) => r.privacy == FamilyPrivacy.community && r.countryId == countryId).toList();
    return pageOf(mineShared, cursor, limit);
  }

  Future<FamilyRecipe?> byId(String id) async {
    for (final r in local()) {
      if (r.id == id) return r;
    }
    final db = _db;
    if (db == null) return null;
    try {
      final d = await db.collection('family_recipes').doc(id).get();
      return d.exists ? FamilyRecipe.fromJson({...d.data()!, 'id': d.id}) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCapture(VoiceCapture c) async {
    final list = (jsonDecode(_prefs.getString('voice_captures') ?? '[]') as List)..add(c.toJson());
    _prefs.setString('voice_captures', jsonEncode(list));
    await _db?.collection('voice_captures').doc(c.id).set(c.toJson()).catchError((_) {});
  }

  /// Snapshot before each change (recipe_versions).
  Future<void> saveVersion(FamilyRecipe r, String note) async {
    final v = {'recipeId': r.id, 'version': r.version, 'snapshot': r.toJson(), 'changeNote': note, 'createdAt': DateTime.now().toIso8601String()};
    final list = (jsonDecode(_prefs.getString('recipe_versions') ?? '[]') as List)..add(v);
    _prefs.setString('recipe_versions', jsonEncode(list));
    await _db?.collection('recipe_versions').doc('${r.id}_v${r.version}').set(v).catchError((_) {});
  }

  List<Map<String, dynamic>> versionsOf(String id) => (jsonDecode(_prefs.getString('recipe_versions') ?? '[]') as List)
      .whereType<Map>()
      .where((v) => v['recipeId'] == id)
      .map(Map<String, dynamic>.from)
      .toList();
}

/// stores / store_inventory / confirmations / ingredients.
class StoreRepository {
  StoreRepository(this._prefs);
  final SharedPreferences _prefs;
  FirebaseFirestore? get _db => FirebaseBootstrap.ready ? FirebaseFirestore.instance : null;

  List<Store>? _seed;

  /// Seeded real shops (assets/data/stores.json, seedData: true) + shops users added.
  Future<List<Store>> all() async {
    _seed ??= ((jsonDecode(await rootBundle.loadString('assets/data/stores.json')) as List)
        .whereType<Map>()
        .map(Store.fromJson)
        .toList());
    final added = (jsonDecode(_prefs.getString('stores_added') ?? '[]') as List).whereType<Map>().map(Store.fromJson);
    return [..._seed!, ...added];
  }

  /// Shops in a city (or everywhere), paginated. Firestore when live, else bundled data.
  Future<PageResult<Store>> storesPage({String? city, Object? cursor, int limit = kPageSize}) async {
    final db = _db;
    if (db != null && cursor is! int) {
      try {
        Query<Map<String, dynamic>> q = db.collection('stores');
        if (city != null && city.isNotEmpty) q = q.where('cityKey', isEqualTo: city.toLowerCase());
        final p = await firestorePage(q.orderBy('name'), (d, id) => Store.fromJson({...d, 'id': id}), cursor: cursor, limit: limit);
        if (p.items.isNotEmpty || cursor != null) return p;
      } catch (_) {}
    }
    final list = (await all()).where((s) => city == null || city.isEmpty || s.city.toLowerCase() == city.toLowerCase()).toList();
    return pageOf(list, cursor, limit);
  }

  Future<void> addStore(Store s) async {
    final added = (jsonDecode(_prefs.getString('stores_added') ?? '[]') as List)..add(s.toJson());
    _prefs.setString('stores_added', jsonEncode(added));
    // Goes to moderation before other people see it.
    await _db?.collection('stores').doc(s.id).set({...s.toJson(), 'status': 'pending_review', 'createdAt': FieldValue.serverTimestamp()}).catchError((_) {});
  }

  // ---- live stock
  Map<String, StoreInventory> _localInventory() => (jsonDecode(_prefs.getString('store_inventory') ?? '{}') as Map)
      .map((k, v) => MapEntry('$k', StoreInventory.fromJson(v as Map)));

  static String invKey(String storeId, String ingredientId) => '${storeId}_$ingredientId';
  static String ingredientId(String name) => slugify(name);

  Future<StoreInventory?> inventory(String storeId, String ingredientId) async {
    final db = _db;
    if (db != null) {
      try {
        final d = await db.collection('store_inventory').doc(invKey(storeId, ingredientId)).get();
        if (d.exists) return StoreInventory.fromJson(d.data()!);
      } catch (_) {}
    }
    return _localInventory()[invKey(storeId, ingredientId)];
  }

  Future<StoreInventory> confirm(Confirmation c) async {
    final all = _localInventory();
    final key = invKey(c.storeId, c.ingredientId);
    final prev = all[key] ?? StoreInventory(storeId: c.storeId, ingredientId: c.ingredientId);
    final next = prev.apply(c);
    all[key] = next;
    _prefs.setString('store_inventory', jsonEncode(all.map((k, v) => MapEntry(k, v.toJson()))));
    final db = _db;
    if (db != null) {
      // The Cloud Function `onConfirmation` folds this into store_inventory for everyone.
      try {
        await db.collection('confirmations').add({...c.toJson(), 'at': FieldValue.serverTimestamp()});
      } catch (_) {}
    }
    return next;
  }

  /// Ingredients people have confirmed at this shop (for Store Detail).
  Future<List<StoreInventory>> inventoryForStore(String storeId) async {
    final db = _db;
    if (db != null) {
      try {
        final snap = await db.collection('store_inventory').where('storeId', isEqualTo: storeId).limit(kPageSize).get();
        if (snap.docs.isNotEmpty) return snap.docs.map((d) => StoreInventory.fromJson(d.data())).toList();
      } catch (_) {}
    }
    return _localInventory().values.where((i) => i.storeId == storeId).toList();
  }
}
