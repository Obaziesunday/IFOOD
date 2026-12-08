import 'package:flutter/foundation.dart';

import '../core/text_utils.dart';
import '../models/country.dart';
import '../models/filters.dart';
import '../models/page.dart';
import '../models/pantry.dart';
import '../models/recipe.dart';
import '../services/cloud.dart';
import 'content_repository.dart';
import 'local_content_repository.dart';
import 'request_store.dart';

/// Dishes, drinks, countries and pantry items come from the content bundled in the app.
/// What people send in (dish requests, video suggestions, new recipes) goes to the online
/// inbox (Supabase) for review; while offline it is queued on the device and sent later.
class HybridContentRepository extends ContentRepository {
  HybridContentRepository({required this.local, RequestStore? requests}) : _requests = requests ?? RequestStore();

  final LocalContentRepository local;
  final RequestStore _requests;

  bool get _online => Cloud.ready && Cloud.uid != null;

  /// Sends anything that was queued while offline.
  Future<void> probe() async {
    if (!_online) return;
    try {
      for (final r in await _requests.pendingRequests()) {
        await _requestDish(r['dishName'], r['countryId'], r['type'], null);
      }
      for (final s in await _requests.pendingSubmissions()) {
        await _submit(s['countryId'], s['dishName'], s['ingredients'], s['steps'], s['kind'], null, s['authorName']);
      }
      for (final v in await _requests.pendingVideos()) {
        await _suggestVideo(v['recipeId'], v['youtubeUrl'], null);
      }
      await _requests.clear();
    } catch (e) {
      debugPrint('Could not send queued requests yet: $e');
    }
  }

  Future<void> _put(String collection, Map<String, dynamic> data) async {
    if (!_online) throw StateError('offline');
    await Cloud.add(collection, {...data, 'userId': Cloud.uid, 'createdAt': Cloud.now()});
  }

  Future<void> _submit(String countryId, String dishName, String ingredients, String steps, String kind, String? userId, String? authorName) =>
      _put('submitted_recipes', {
        'countryId': countryId,
        'dishName': dishName,
        'ingredients': ingredients,
        'steps': steps,
        'kind': kind,
        'authorName': authorName,
        'status': 'pending_review',
      });

  Future<void> _requestDish(String dishName, String countryId, String type, String? userId) => _put('requested_dishes', {
        'key': '${countryId}_${type}_${slugify(dishName)}',
        'dishName': titleCase(dishName.trim()),
        'countryId': countryId,
        'type': type,
      });

  Future<void> _suggestVideo(String recipeId, String youtubeUrl, String? userId) =>
      _put('suggested_videos', {'recipeId': recipeId, 'youtubeUrl': youtubeUrl});

  @override
  Future<List<Country>> countries() => local.countries();

  @override
  Future<PageResult<Country>> countriesPage({String search = '', String? region, Object? cursor, int limit = kPageSize}) =>
      local.countriesPage(search: search, region: region, cursor: cursor, limit: limit);

  @override
  Future<PageResult<Recipe>> recipes(RecipeQuery query, {Object? cursor, int limit = kPageSize}) =>
      local.recipes(query, cursor: cursor, limit: limit);

  @override
  Future<Recipe?> recipe(String id) => local.recipe(id);

  @override
  Future<PageResult<PantryItem>> searchPantry(String query, {Object? cursor, int limit = kPageSize}) =>
      local.searchPantry(query, cursor: cursor, limit: limit);

  @override
  Future<PantryItem?> pantryItem(String id) => local.pantryItem(id);

  @override
  Future<TrendingInfo> trending(String location) => local.trending(location);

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
    try {
      return await _submit(countryId, dishName, ingredients, steps, kind, userId, authorName);
    } catch (_) {}
    await local.submitRecipe(
        countryId: countryId, dishName: dishName, ingredients: ingredients, steps: steps, kind: kind, authorName: authorName);
  }

  @override
  Future<void> requestDish({required String dishName, required String countryId, required String type, String? userId}) async {
    try {
      return await _requestDish(dishName, countryId, type, userId);
    } catch (_) {}
    await local.requestDish(dishName: dishName, countryId: countryId, type: type);
  }

  @override
  Future<void> suggestVideo({required String recipeId, required String youtubeUrl, String? userId}) async {
    try {
      return await _suggestVideo(recipeId, youtubeUrl, userId);
    } catch (_) {}
    await local.suggestVideo(recipeId: recipeId, youtubeUrl: youtubeUrl);
  }
}
