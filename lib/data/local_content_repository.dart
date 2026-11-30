import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/text_utils.dart';
import '../models/country.dart';
import '../models/filters.dart';
import '../models/page.dart';
import '../models/pantry.dart';
import '../models/recipe.dart';
import 'catalog_mapper.dart';
import 'content_repository.dart';
import 'request_store.dart';

typedef AssetReader = Future<String> Function(String path);

/// Offline content from bundled JSON (assets/data). Same shape as Firestore.
class LocalContentRepository extends ContentRepository {
  LocalContentRepository({AssetReader? reader, RequestStore? requests})
      : _read = reader ?? rootBundle.loadString,
        _requests = requests ?? RequestStore();

  final AssetReader _read;
  final RequestStore _requests;

  List<Country>? _countries;
  Map<String, Map<String, dynamic>>? _videos;
  final Map<String, List<Recipe>> _foods = {};
  final Map<String, List<Recipe>> _drinks = {};
  List<PantryItem>? _pantry;
  Map<String, dynamic>? _trending;

  Future<dynamic> _json(String path, Object fallback) async {
    try {
      return jsonDecode(await _read(path));
    } catch (_) {
      return fallback;
    }
  }

  @override
  Future<List<Country>> countries() async {
    if (_countries != null) return _countries!;
    final raw = await _json('assets/data/countries.json', const []);
    final list = (raw as List).whereType<Map>().map((e) => Country.fromJson(Map<String, dynamic>.from(e))).toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    return _countries = list;
  }

  Map<String, Map<String, dynamic>>? _photos;

  /// Real dish photos (Wikimedia Commons), keyed by recipe id — see tool/match_photos.py.
  Future<Map<String, Map<String, dynamic>>> _photoMap() async {
    if (_photos != null) return _photos!;
    final raw = await _json('assets/data/photos.json', const {});
    return _photos = (raw as Map).map((k, v) => MapEntry('$k', Map<String, dynamic>.from(v as Map)));
  }

  static void _applyPhoto(Map<String, dynamic> m, Map<String, dynamic>? ph) {
    if (ph == null || '${m['imageUrl'] ?? ''}'.isNotEmpty) return;
    m['imageUrl'] = ph['url'];
    final who = '${ph['artist'] ?? ''}'.trim();
    final lic = '${ph['license'] ?? ''}';
    final site = lic.startsWith('Pexels') ? 'Pexels' : 'Wikimedia Commons';
    m['imageCredit'] = [if (who.isNotEmpty) who, if (!lic.startsWith('Pexels')) lic, site].where((x) => x.isNotEmpty).join(' · ');
    m['imageSource'] = ph['file'] ?? ph['page'] ?? '';
  }

  Future<Map<String, Map<String, dynamic>>> _videoMap() async {
    if (_videos != null) return _videos!;
    final raw = await _json('assets/data/videos.json', const {});
    return _videos = (raw as Map).map((k, v) => MapEntry('$k', Map<String, dynamic>.from(v as Map)));
  }

  Future<void> _loadCountry(String cid) async {
    if (_foods.containsKey(cid)) return;
    final videos = await _videoMap();
    final photos = await _photoMap();
    Recipe sig(Map e, RecipeKind kind) {
      final m = Map<String, dynamic>.from(e);
      m['kind'] = kind.name;
      _applyPhoto(m, photos['${m['id']}']);
      final v = videos[m['id']];
      if (v != null && (m['youtubeVideoId'] ?? '') == '') m.addAll(v);
      return Recipe.fromJson(m);
    }

    // The 10 launch countries have curated recipe files; every country's other dishes
    // come from dishes.json (one file, every dish, no cap).
    final curated = (await countries()).any((c) => c.id == cid && c.signature);
    final foods = (!curated ? const [] : (await _json('assets/data/recipes/$cid.json', const [])) as List)
        .whereType<Map>()
        .map((e) => sig(e, RecipeKind.food))
        .toList();
    final drinks = (!curated ? const [] : (await _json('assets/data/drinks/$cid.json', const [])) as List)
        .whereType<Map>()
        .map((e) => sig(e, RecipeKind.drink))
        .toList();
    final dishes = (await _dishes())[cid] ?? const [];
    _foods[cid] = [...foods, ...dishes.where((r) => !r.isDrink)];
    _drinks[cid] = [...drinks, ...dishes.where((r) => r.isDrink)];
    _sortSignatureFirst(_foods[cid]!);
  }

  static void _sortSignatureFirst(List<Recipe> l) {
    final sig = l.where((r) => r.isSignature).toList();
    final rest = l.where((r) => !r.isSignature).toList();
    l
      ..clear()
      ..addAll(sig)
      ..addAll(rest);
  }

  Map<String, List<Recipe>>? _dishMap;
  Future<Map<String, List<Recipe>>>? _dishLoading;

  /// assets/data/dishes.json grouped by country (loaded once, lazily).
  Future<Map<String, List<Recipe>>> _dishes() {
    if (_dishMap != null) return Future.value(_dishMap!);
    return _dishLoading ??= () async {
      final raw = await _json('assets/data/dishes.json', const []);
      final videos = await _videoMap();
      final photos = await _photoMap();
      final out = <String, List<Recipe>>{};
      for (final e in (raw as List).whereType<Map>()) {
        final m = Map<String, dynamic>.from(e);
        _applyPhoto(m, photos['${m['id']}']);
        final v = videos[m['id']];
        if (v != null) m['video'] = v;
        final cid = '${m['countryId']}';
        (out[cid] ??= []).add(communityFromCatalog(cid, m, drink: m['drink'] == true));
      }
      return _dishMap = out;
    }();
  }

  @override
  Future<PageResult<Country>> countriesPage({String search = '', String? region, Object? cursor, int limit = kPageSize}) async {
    var list = (await countries()).where((c) => region == null || c.region == region);
    if (search.trim().isNotEmpty) {
      final scored = list
          .map((c) => (c, matchScore(search, [c.name, c.adjective, c.iso2, ...c.nameTranslations.values])))
          .where((e) => e.$2 > 0)
          .toList()
        ..sort((a, b) => b.$2.compareTo(a.$2));
      list = scored.map((e) => e.$1);
    }
    final all = list.toList();
    final start = ((cursor as int?) ?? 0).clamp(0, all.length);
    final end = (start + limit).clamp(0, all.length);
    return PageResult(items: all.sublist(start, end), cursor: end, hasMore: end < all.length);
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
  }) =>
      _requests.addSubmission({
        'countryId': countryId,
        'dishName': dishName,
        'ingredients': ingredients,
        'steps': steps,
        'kind': kind,
        'authorName': authorName,
      });

  Future<List<Recipe>> _pool(RecipeQuery q) async {
    final drinks = q.kind == RecipeKind.drink || q.filter == RecipeFilter.drinks;
    final ids = q.countryId != null ? [q.countryId!] : (await countries()).map((c) => c.id).toList();
    final out = <Recipe>[];
    for (final id in ids) {
      await _loadCountry(id);
      out.addAll(drinks ? _drinks[id]! : _foods[id]!);
    }
    if (q.countryId == null) {
      // Every country's Signature dishes first.
      _sortSignatureFirst(out);
    }
    return out;
  }

  /// Relevance of a recipe for a search query. 0 = no match.
  static double score(Recipe r, String query) {
    final t = matchScore(query, [r.title, ...r.aliases, ...r.translations.values.map((m) => m['title'] ?? '')]);
    if (t > 0) return t + (r.isSignature ? 0.05 : 0);
    final ing = matchScore(query, r.ingredients.map((i) => i.name).toList());
    if (ing > 0) return ing * 0.6;
    final tag = matchScore(query, [...r.tags, r.category]);
    return tag * 0.4;
  }

  @override
  Future<PageResult<Recipe>> recipes(RecipeQuery query, {Object? cursor, int limit = kPageSize}) async {
    var list = (await _pool(query)).where(query.filter == RecipeFilter.drinks ? (_) => true : query.filter.matches);
    if (query.search.trim().isNotEmpty) {
      final scored = list.map((r) => (r, score(r, query.search))).where((e) => e.$2 > 0).toList()
        ..sort((a, b) => b.$2.compareTo(a.$2));
      list = scored.map((e) => e.$1);
    }
    final all = list.toList();
    final start = (cursor as int?) ?? 0;
    final end = (start + limit).clamp(0, all.length);
    return PageResult(items: all.sublist(start.clamp(0, all.length), end), cursor: end, hasMore: end < all.length);
  }

  @override
  Future<Recipe?> recipe(String id) async {
    final cid = (await countries()).map((c) => c.id).firstWhere((c) => id.startsWith('$c-'), orElse: () => '');
    if (cid.isEmpty) return null;
    await _loadCountry(cid);
    for (final r in [..._foods[cid]!, ..._drinks[cid]!]) {
      if (r.id == id) return r;
    }
    return null;
  }

  Future<List<PantryItem>> _allPantry() async {
    if (_pantry != null) return _pantry!;
    final out = <PantryItem>[];
    for (final c in await countries()) {
      final raw = await _json('assets/data/pantry/${c.id}.json', const []);
      out.addAll((raw as List).whereType<Map>().map((e) => PantryItem.fromJson(Map<String, dynamic>.from(e))));
    }
    return _pantry = out;
  }

  @override
  Future<PageResult<PantryItem>> searchPantry(String query, {Object? cursor, int limit = kPageSize}) async {
    final all = await _allPantry();
    List<PantryItem> res;
    if (query.trim().isEmpty) {
      res = all;
    } else {
      final scored = all
          .map((p) {
            var s = matchScore(query, [p.name, ...p.aliases, ...p.nameTranslations.values]);
            if (s == 0) s = matchScore(query, p.swaps.map((e) => e.swapName).toList()) * 0.5;
            return (p, s);
          })
          .where((e) => e.$2 > 0)
          .toList()
        ..sort((a, b) => b.$2.compareTo(a.$2));
      res = scored.map((e) => e.$1).toList();
    }
    final start = (cursor as int?) ?? 0;
    final end = (start + limit).clamp(0, res.length);
    return PageResult(items: res.sublist(start.clamp(0, res.length), end), cursor: end, hasMore: end < res.length);
  }

  @override
  Future<PantryItem?> pantryItem(String id) async {
    for (final p in await _allPantry()) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Future<TrendingInfo> trending(String location) async {
    _trending ??= Map<String, dynamic>.from(await _json('assets/data/trending.json', const {}) as Map);
    final t = (_trending![location] ?? _trending!['other']) as Map?;
    if (t == null) return const TrendingInfo(city: '', recipeIds: []);
    return TrendingInfo(city: '${t['city']}', recipeIds: (t['recipeIds'] as List).map((e) => '$e').toList());
  }

  @override
  Future<void> requestDish({required String dishName, required String countryId, required String type, String? userId}) =>
      _requests.addRequest(dishName: dishName, countryId: countryId, type: type);

  @override
  Future<void> suggestVideo({required String recipeId, required String youtubeUrl, String? userId}) =>
      _requests.addVideoSuggestion(recipeId: recipeId, youtubeUrl: youtubeUrl);
}
