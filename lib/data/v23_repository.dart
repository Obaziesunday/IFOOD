import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/text_utils.dart';
import '../models/family_recipe.dart';
import '../models/page.dart';
import '../models/store.dart';
import '../services/cloud.dart';

/// Pages a local list with an integer offset cursor (same contract as Firestore pages).
PageResult<T> pageOf<T>(List<T> all, Object? cursor, int limit) {
  final start = cursor is int ? cursor : 0;
  final end = (start + limit).clamp(0, all.length);
  return PageResult(items: all.sublist(start.clamp(0, all.length), end), cursor: end, hasMore: end < all.length);
}

/// Runs one page of a cloud query (limit + offset; the cursor is the next offset).
Future<PageResult<T>> cloudPage<T>(
  String collection,
  T Function(Map<String, dynamic> data, String id) map, {
  Map<String, String> where = const {},
  bool mine = false,
  String? orderBy,
  bool descending = true,
  Object? cursor,
  int limit = kPageSize,
}) async {
  final offset = cursor is int ? cursor : 0;
  final rows = await Cloud.query(collection, where: where, mine: mine, orderBy: orderBy, descending: descending, offset: offset, limit: limit);
  return PageResult(
    items: [for (final r in rows) map(r.data, r.id)],
    cursor: offset + rows.length,
    hasMore: rows.length == limit,
  );
}

/// family_recipes / voice_captures / recipe_versions.
/// Every recipe is kept on the device too, so Grandma Mode works offline.
class FamilyRecipeRepository {
  FamilyRecipeRepository(this._prefs);
  final SharedPreferences _prefs;
  bool get _live => Cloud.ready && Cloud.uid != null;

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
    if (_live) await Cloud.set('family_recipes', r.id, r.toJson()).catchError((_) {});
  }

  Future<void> delete(String id) async {
    _saveLocal(local()..removeWhere((x) => x.id == id));
    if (_live) await Cloud.delete('family_recipes', id).catchError((_) {});
  }

  /// My recipes (all privacy levels), newest first.
  Future<PageResult<FamilyRecipe>> mine(String? uid, {Object? cursor, int limit = kPageSize}) async {
    if (_live) {
      try {
        final p = await cloudPage('family_recipes', (d, id) => FamilyRecipe.fromJson({...d, 'id': id}), mine: true, cursor: cursor, limit: limit);
        if (p.items.isNotEmpty || cursor != null) return p;
      } catch (_) {}
    }
    return pageOf(local(), cursor, limit);
  }

  /// Community recipes for a country ("Family Recipes" on Country Detail).
  /// Private and family-only recipes are never returned.
  Future<PageResult<FamilyRecipe>> community(String countryId, {Object? cursor, int limit = kPageSize}) async {
    if (Cloud.ready) {
      try {
        return await cloudPage('family_recipes', (d, id) => FamilyRecipe.fromJson({...d, 'id': id}),
            where: {'privacy': 'community', 'countryId': countryId}, cursor: cursor, limit: limit);
      } catch (_) {}
    }
    final mineShared = local().where((r) => r.privacy == FamilyPrivacy.community && r.countryId == countryId).toList();
    return pageOf(mineShared, cursor, limit);
  }

  Future<FamilyRecipe?> byId(String id) async {
    for (final r in local()) {
      if (r.id == id) return r;
    }
    try {
      final d = await Cloud.get('family_recipes', id);
      return d == null ? null : FamilyRecipe.fromJson({...d, 'id': id});
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCapture(VoiceCapture c) async {
    final list = (jsonDecode(_prefs.getString('voice_captures') ?? '[]') as List)..add(c.toJson());
    _prefs.setString('voice_captures', jsonEncode(list));
    if (_live) await Cloud.set('voice_captures', c.id, c.toJson()).catchError((_) {});
  }

  /// Snapshot before each change (recipe_versions).
  Future<void> saveVersion(FamilyRecipe r, String note) async {
    final v = {'recipeId': r.id, 'version': r.version, 'snapshot': r.toJson(), 'changeNote': note, 'createdAt': DateTime.now().toIso8601String()};
    final list = (jsonDecode(_prefs.getString('recipe_versions') ?? '[]') as List)..add(v);
    _prefs.setString('recipe_versions', jsonEncode(list));
    if (_live) await Cloud.set('recipe_versions', '${r.id}_v${r.version}', v).catchError((_) {});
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
  bool get _live => Cloud.ready && Cloud.uid != null;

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
    if (Cloud.ready && (cursor == null || cursor is _CloudCursor)) {
      try {
        final off = cursor is _CloudCursor ? cursor.offset : 0;
        final p = await cloudPage('stores', (d, id) => Store.fromJson({...d, 'id': id}),
            where: {'status': 'live', if (city != null && city.isNotEmpty) 'cityKey': city.toLowerCase()},
            orderBy: 'name', descending: false, cursor: off, limit: limit);
        if (p.items.isNotEmpty || off > 0) {
          // Shops this person added are still waiting for review: show them to their author.
          final mine = off > 0
              ? const <Store>[]
              : (jsonDecode(_prefs.getString('stores_added') ?? '[]') as List)
                  .whereType<Map>()
                  .map(Store.fromJson)
                  .where((s) => (city == null || city.isEmpty || s.city.toLowerCase() == city.toLowerCase()) && !p.items.any((x) => x.id == s.id));
          return PageResult(items: [...mine, ...p.items], cursor: _CloudCursor(p.cursor as int), hasMore: p.hasMore);
        }
      } catch (_) {}
    }
    final list = (await all()).where((s) => city == null || city.isEmpty || s.city.toLowerCase() == city.toLowerCase()).toList();
    return pageOf(list, cursor, limit);
  }

  Future<void> addStore(Store s) async {
    final added = (jsonDecode(_prefs.getString('stores_added') ?? '[]') as List)..add(s.toJson());
    _prefs.setString('stores_added', jsonEncode(added));
    // Goes to moderation before other people see it.
    if (_live) await Cloud.set('stores', s.id, {...s.toJson(), 'status': 'pending_review', 'createdAt': Cloud.now()}).catchError((_) {});
  }

  // ---- live stock
  Map<String, StoreInventory> _localInventory() => (jsonDecode(_prefs.getString('store_inventory') ?? '{}') as Map)
      .map((k, v) => MapEntry('$k', StoreInventory.fromJson(v as Map)));

  static String invKey(String storeId, String ingredientId) => '${storeId}_$ingredientId';
  static String ingredientId(String name) => slugify(name);

  Future<StoreInventory?> inventory(String storeId, String ingredientId) async {
    if (Cloud.ready) {
      try {
        final d = await Cloud.get('store_inventory', invKey(storeId, ingredientId));
        if (d != null) return StoreInventory.fromJson(d);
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
    if (_live) {
      // The database trigger `on_confirmation` folds this into store_inventory for everyone.
      try {
        await Cloud.add('confirmations', {...c.toJson(), 'userId': Cloud.uid, 'at': Cloud.now()});
      } catch (_) {}
    }
    return next;
  }

  /// Ingredients people have confirmed at this shop (for Store Detail).
  Future<List<StoreInventory>> inventoryForStore(String storeId) async {
    if (Cloud.ready) {
      try {
        final rows = await Cloud.query('store_inventory', where: {'storeId': storeId}, limit: kPageSize);
        if (rows.isNotEmpty) return rows.map((r) => StoreInventory.fromJson(r.data)).toList();
      } catch (_) {}
    }
    return _localInventory().values.where((i) => i.storeId == storeId).toList();
  }
}

/// Page cursor for shops that come from the cloud (so it never mixes with bundled-list offsets).
class _CloudCursor {
  const _CloudCursor(this.offset);
  final int offset;
}
