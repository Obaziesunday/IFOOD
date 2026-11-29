import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/text_utils.dart';
import '../models/country.dart';
import '../models/filters.dart';
import '../models/page.dart';
import '../models/pantry.dart';
import '../models/recipe.dart';
import 'content_repository.dart';
import 'local_content_repository.dart';

/// Firestore-backed content. Collections (see tool/seed_firestore.js):
/// countries, recipes, drinks, pantry, trending, requested_dishes, suggested_videos.
///
/// Every list uses `limit` + `startAfterDocument`, so any number of documents added in
/// the console shows up in the app without a code change.
class FirestoreContentRepository extends ContentRepository {
  FirestoreContentRepository(this.db);
  final FirebaseFirestore db;

  List<Country>? _countries;

  @override
  Future<List<Country>> countries() async {
    if (_countries != null) return _countries!;
    final snap = await db.collection('countries').orderBy('order').get();
    return _countries = snap.docs.map((d) => Country.fromJson({...d.data(), 'id': d.id})).toList();
  }

  @override
  Future<PageResult<Country>> countriesPage({String search = '', String? region, Object? cursor, int limit = kPageSize}) async {
    Query<Map<String, dynamic>> q = db.collection('countries');
    final toks = tokens(search)..sort((a, b) => b.length.compareTo(a.length));
    if (toks.isNotEmpty) q = q.where('searchKeywords', arrayContains: toks.first.length > 15 ? toks.first.substring(0, 15) : toks.first);
    if (region != null) q = q.where('region', isEqualTo: region);
    q = q.orderBy('order').limit(limit);
    if (cursor is DocumentSnapshot) q = q.startAfterDocument(cursor);
    final snap = await q.get();
    return PageResult(
      items: snap.docs.map((d) => Country.fromJson({...d.data(), 'id': d.id})).toList(),
      cursor: snap.docs.isEmpty ? cursor : snap.docs.last,
      hasMore: snap.docs.length == limit,
    );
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
    await db.collection('submitted_recipes').add({
      'countryId': countryId,
      'dishName': dishName,
      'ingredients': ingredients,
      'steps': steps,
      'kind': kind,
      'userId': userId,
      'authorName': authorName,
      'status': 'pending_review',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  CollectionReference<Map<String, dynamic>> _col(RecipeQuery q) =>
      db.collection(q.kind == RecipeKind.drink || q.filter == RecipeFilter.drinks ? 'drinks' : 'recipes');

  Query<Map<String, dynamic>> _base(RecipeQuery q, {String? token}) {
    Query<Map<String, dynamic>> query = _col(q);
    if (q.countryId != null) query = query.where('countryId', isEqualTo: q.countryId);
    if (token != null) {
      query = query.where('searchKeywords', arrayContains: token);
    } else {
      query = switch (q.filter) {
        RecipeFilter.signature => query.where('type', isEqualTo: 'signature'),
        RecipeFilter.community => query.where('type', isEqualTo: 'community'),
        RecipeFilter.withVideo => query.where('hasVideo', isEqualTo: true),
        RecipeFilter.quick => query.where('tags', arrayContains: 'quick'),
        RecipeFilter.spicy => query.where('tags', arrayContains: 'spicy'),
        RecipeFilter.vegetarian => query.where('tags', arrayContains: 'vegetarian'),
        RecipeFilter.sweet => query.where('tags', arrayContains: 'sweet'),
        RecipeFilter.all || RecipeFilter.drinks => query,
      };
    }
    return query.orderBy('sortKey');
  }

  Recipe _toRecipe(DocumentSnapshot<Map<String, dynamic>> d) => Recipe.fromJson({...d.data()!, 'id': d.id});

  /// Signature-only rule: anything not marked `type: signature` is never shown.
  static bool _publishable(Recipe r) => r.isSignature;

  @override
  Future<PageResult<Recipe>> recipes(RecipeQuery q, {Object? cursor, int limit = kPageSize}) async {
    final search = q.search.trim();
    if (search.isEmpty) {
      var query = _base(q).limit(limit);
      if (cursor is DocumentSnapshot) query = query.startAfterDocument(cursor);
      final snap = await query.get();
      return PageResult(
          items: snap.docs.map(_toRecipe).where(_publishable).toList(),
          cursor: snap.docs.isEmpty ? cursor : snap.docs.last,
          hasMore: snap.docs.length == limit);
    }
    // Search: index on the longest token (prefix keywords are stored by the seeder),
    // then score/filter the rest client-side. Keep fetching until the page is full.
    final toks = tokens(search)..sort((a, b) => b.length.compareTo(a.length));
    final token = toks.first.length > 15 ? toks.first.substring(0, 15) : toks.first;
    final out = <Recipe>[];
    var cur = cursor;
    var more = true;
    for (var round = 0; round < 5 && out.length < limit && more; round++) {
      var query = _base(q, token: token).limit(limit * 2);
      if (cur is DocumentSnapshot) query = query.startAfterDocument(cur);
      final snap = await query.get();
      more = snap.docs.length == limit * 2;
      if (snap.docs.isNotEmpty) cur = snap.docs.last;
      out.addAll(snap.docs
          .map(_toRecipe)
          .where(_publishable)
          .where((r) => q.filter == RecipeFilter.drinks || q.filter.matches(r))
          .where((r) => LocalContentRepository.score(r, search) > 0));
    }
    out.sort((a, b) => LocalContentRepository.score(b, search).compareTo(LocalContentRepository.score(a, search)));
    return PageResult(items: out, cursor: cur, hasMore: more);
  }

  @override
  Future<Recipe?> recipe(String id) async {
    for (final c in ['recipes', 'drinks']) {
      final d = await db.collection(c).doc(id).get();
      if (d.exists && _publishable(_toRecipe(d))) return _toRecipe(d);
    }
    return null;
  }

  @override
  Future<PageResult<PantryItem>> searchPantry(String query, {Object? cursor, int limit = kPageSize}) async {
    Query<Map<String, dynamic>> q = db.collection('pantry');
    final toks = tokens(query)..sort((a, b) => b.length.compareTo(a.length));
    if (toks.isNotEmpty) q = q.where('searchKeywords', arrayContains: toks.first);
    q = q.orderBy('name').limit(limit);
    if (cursor is DocumentSnapshot) q = q.startAfterDocument(cursor);
    final snap = await q.get();
    return PageResult(
      items: snap.docs.map((d) => PantryItem.fromJson({...d.data(), 'id': d.id})).toList(),
      cursor: snap.docs.isEmpty ? cursor : snap.docs.last,
      hasMore: snap.docs.length == limit,
    );
  }

  @override
  Future<PantryItem?> pantryItem(String id) async {
    final d = await db.collection('pantry').doc(id).get();
    return d.exists ? PantryItem.fromJson({...d.data()!, 'id': d.id}) : null;
  }

  @override
  Future<TrendingInfo> trending(String location) async {
    var d = await db.collection('trending').doc(location).get();
    if (!d.exists) d = await db.collection('trending').doc('other').get();
    final m = d.data() ?? const {};
    return TrendingInfo(city: '${m['city'] ?? ''}', recipeIds: (m['recipeIds'] as List? ?? []).map((e) => '$e').toList());
  }

  @override
  Future<void> requestDish({required String dishName, required String countryId, required String type, String? userId}) async {
    final id = '${countryId}_${type}_${slugify(dishName)}';
    await db.collection('requested_dishes').doc(id).set({
      'dishName': titleCase(dishName.trim()),
      'countryId': countryId,
      'type': type,
      'votes': FieldValue.increment(1),
      'userIds': FieldValue.arrayUnion([?userId]),
      'userId': ?userId,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Future<void> suggestVideo({required String recipeId, required String youtubeUrl, String? userId}) async {
    await db.collection('suggested_videos').add({
      'recipeId': recipeId,
      'youtubeUrl': youtubeUrl,
      'suggestedBy': userId,
      'votes': 1,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}
