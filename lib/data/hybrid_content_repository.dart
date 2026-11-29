import 'package:flutter/foundation.dart';

import '../models/country.dart';
import '../models/filters.dart';
import '../models/page.dart';
import '../models/pantry.dart';
import '../models/recipe.dart';
import 'content_repository.dart';
import 'firestore_content_repository.dart';
import 'local_content_repository.dart';
import 'request_store.dart';

/// Uses Firestore when it is configured and seeded, otherwise (or on any error) the
/// bundled JSON. Cursors are tagged so a page fetched from one source is never
/// continued against the other.
class HybridContentRepository extends ContentRepository {
  HybridContentRepository({required this.local, this.remote, RequestStore? requests})
      : _requests = requests ?? RequestStore();

  final LocalContentRepository local;
  final FirestoreContentRepository? remote;
  final RequestStore _requests;
  bool _remoteOk = true;

  bool get usingRemote => remote != null && _remoteOk;

  Future<T> _try<T>(Future<T> Function(ContentRepository r) f, {bool Function(T v)? isEmpty}) async {
    if (usingRemote) {
      try {
        final v = await f(remote!);
        if (isEmpty == null || !isEmpty(v)) return v;
      } catch (e) {
        debugPrint('Firestore unavailable, using bundled content: $e');
        _remoteOk = false;
      }
    }
    return f(local);
  }

  /// Checks Firestore has been seeded; if not, stays on local content.
  Future<void> probe() async {
    if (remote == null) return;
    try {
      final c = await remote!.countries();
      _remoteOk = c.isNotEmpty;
      if (_remoteOk) await _flushPending();
    } catch (e) {
      _remoteOk = false;
    }
  }

  Future<void> _flushPending() async {
    final reqs = await _requests.pendingRequests();
    final vids = await _requests.pendingVideos();
    for (final r in reqs) {
      await remote!.requestDish(dishName: r['dishName'], countryId: r['countryId'], type: r['type']);
    }
    for (final s in await _requests.pendingSubmissions()) {
      await remote!.submitRecipe(
          countryId: s['countryId'], dishName: s['dishName'], ingredients: s['ingredients'], steps: s['steps'], kind: s['kind'],
          authorName: s['authorName']);
    }
    for (final v in vids) {
      await remote!.suggestVideo(recipeId: v['recipeId'], youtubeUrl: v['youtubeUrl']);
    }
    await _requests.clear();
  }

  @override
  Future<List<Country>> countries() => _try((r) => r.countries(), isEmpty: (v) => v.isEmpty);

  @override
  Future<PageResult<Country>> countriesPage({String search = '', String? region, Object? cursor, int limit = kPageSize}) async {
    if (cursor is _Tagged) {
      return _wrap(cursor.remote,
          await (cursor.remote ? remote! : local).countriesPage(search: search, region: region, cursor: cursor.inner, limit: limit));
    }
    if (usingRemote) {
      try {
        final p = await remote!.countriesPage(search: search, region: region, limit: limit);
        if (p.items.isNotEmpty || search.isEmpty) return _wrap(true, p);
      } catch (_) {}
    }
    return _wrap(false, await local.countriesPage(search: search, region: region, limit: limit));
  }

  @override
  Future<void> submitRecipe({
    required String countryId,
    required String dishName,
    required String ingredients,
    required String steps,
    required String kind,
    String? userId,
    String? authorName,
  }) async {
    if (usingRemote) {
      try {
        return await remote!.submitRecipe(
            countryId: countryId, dishName: dishName, ingredients: ingredients, steps: steps, kind: kind, userId: userId, authorName: authorName);
      } catch (_) {}
    }
    await local.submitRecipe(
        countryId: countryId, dishName: dishName, ingredients: ingredients, steps: steps, kind: kind, authorName: authorName);
  }

  @override
  Future<PageResult<Recipe>> recipes(RecipeQuery query, {Object? cursor, int limit = kPageSize}) async {
    if (cursor is _Tagged) {
      return _wrap(cursor.remote, await (cursor.remote ? remote! : local).recipes(query, cursor: cursor.inner, limit: limit));
    }
    if (usingRemote) {
      try {
        return _wrap(true, await remote!.recipes(query, limit: limit));
      } catch (e) {
        debugPrint('Firestore query failed, using bundled content: $e');
      }
    }
    return _wrap(false, await local.recipes(query, limit: limit));
  }

  PageResult<T> _wrap<T>(bool remote, PageResult<T> p) =>
      PageResult(items: p.items, cursor: _Tagged(remote, p.cursor), hasMore: p.hasMore);

  @override
  Future<Recipe?> recipe(String id) async {
    final r = await _try((r) => r.recipe(id), isEmpty: (v) => v == null);
    return r ?? (usingRemote ? local.recipe(id) : null);
  }

  @override
  Future<PageResult<PantryItem>> searchPantry(String query, {Object? cursor, int limit = kPageSize}) async {
    if (cursor is _Tagged) {
      return _wrap(cursor.remote, await (cursor.remote ? remote! : local).searchPantry(query, cursor: cursor.inner, limit: limit));
    }
    if (usingRemote) {
      try {
        final p = await remote!.searchPantry(query, limit: limit);
        if (p.items.isNotEmpty) return _wrap(true, p);
      } catch (_) {}
    }
    return _wrap(false, await local.searchPantry(query, limit: limit));
  }

  @override
  Future<PantryItem?> pantryItem(String id) async =>
      await _try((r) => r.pantryItem(id), isEmpty: (v) => v == null) ?? await local.pantryItem(id);

  @override
  Future<TrendingInfo> trending(String location) =>
      _try((r) => r.trending(location), isEmpty: (v) => v.recipeIds.isEmpty);

  @override
  Future<void> requestDish({required String dishName, required String countryId, required String type, String? userId}) async {
    if (usingRemote) {
      try {
        return await remote!.requestDish(dishName: dishName, countryId: countryId, type: type, userId: userId);
      } catch (_) {}
    }
    await local.requestDish(dishName: dishName, countryId: countryId, type: type);
  }

  @override
  Future<void> suggestVideo({required String recipeId, required String youtubeUrl, String? userId}) async {
    if (usingRemote) {
      try {
        return await remote!.suggestVideo(recipeId: recipeId, youtubeUrl: youtubeUrl, userId: userId);
      } catch (_) {}
    }
    await local.suggestVideo(recipeId: recipeId, youtubeUrl: youtubeUrl);
  }
}

class _Tagged {
  const _Tagged(this.remote, this.inner);
  final bool remote;
  final Object? inner;
}
