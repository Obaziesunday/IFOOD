import 'package:flutter/foundation.dart';

import '../data/content_repository.dart';
import '../models/country.dart';
import '../models/filters.dart';
import '../models/recipe.dart';
import '../models/pantry.dart';

/// Holds the repository plus small caches (countries, recipes by id, pantry items).
class ContentProvider extends ChangeNotifier {
  ContentProvider(this.repo);
  final ContentRepository repo;

  List<Country> countries = const [];
  final Map<String, Recipe> _recipes = {};
  final Map<String, PantryItem?> _pantry = {};

  List<Recipe>? _all;

  /// When the content was last loaded (shown as "UPDATED X MIN AGO").
  DateTime loadedAt = DateTime.now();
  int? _drinkCount;

  /// Number of Signature recipes + drinks available.
  Future<int> signatureCount() async {
    final foods = (await allRecipes()).where((r) => r.isSignature).length;
    if (_drinkCount == null) {
      var n = 0;
      Object? cursor;
      var more = true;
      while (more) {
        final p = await repo.recipes(const RecipeQuery(kind: RecipeKind.drink), cursor: cursor, limit: 500);
        n += p.items.where((r) => r.isSignature).length;
        cursor = p.cursor;
        more = p.hasMore && p.items.isNotEmpty;
      }
      _drinkCount = n;
    }
    return foods + _drinkCount!;
  }

  /// Signature (fully curated) countries, in launch order.
  List<Country> get signatureCountries => countries.where((c) => c.signature).toList();

  /// Every food recipe (paged through the repository) — for Fridge To Feast / Budget.
  Future<List<Recipe>> allRecipes() async {
    if (_all != null) return _all!;
    final out = <Recipe>[];
    Object? cursor;
    var more = true;
    while (more) {
      final p = await repo.recipes(const RecipeQuery(), cursor: cursor, limit: 500);
      out.addAll(p.items);
      cursor = p.cursor;
      more = p.hasMore && p.items.isNotEmpty;
    }
    remember(out);
    return _all = out;
  }

  final Map<String, List<Recipe>> _byCountry = {};
  List<Recipe>? _everything;

  /// Every dish AND drink of all countries (for global search).
  Future<List<Recipe>> everything() async {
    if (_everything != null) return _everything!;
    final out = [...await allRecipes()];
    Object? cursor;
    var more = true;
    while (more) {
      final p = await repo.recipes(const RecipeQuery(kind: RecipeKind.drink), cursor: cursor, limit: 500);
      out.addAll(p.items);
      cursor = p.cursor;
      more = p.hasMore && p.items.isNotEmpty;
    }
    remember(out);
    return _everything = out;
  }

  /// Every dish and drink of one country (all pages).
  Future<List<Recipe>> countryDishes(String countryId) async {
    if (_byCountry[countryId] != null) return _byCountry[countryId]!;
    final out = <Recipe>[];
    for (final kind in RecipeKind.values) {
      Object? cursor;
      var more = true;
      while (more) {
        final p = await repo.recipes(RecipeQuery(countryId: countryId, kind: kind), cursor: cursor, limit: 500);
        out.addAll(p.items);
        cursor = p.cursor;
        more = p.hasMore && p.items.isNotEmpty;
      }
    }
    remember(out);
    return _byCountry[countryId] = out;
  }

  Future<void> init() async {
    countries = await repo.countries();
    loadedAt = DateTime.now();
    notifyListeners();
  }

  Country? country(String? id) {
    for (final c in countries) {
      if (c.id == id) return c;
    }
    return null;
  }

  Recipe? cached(String id) => _recipes[id];

  void remember(Iterable<Recipe> rs) {
    for (final r in rs) {
      _recipes[r.id] = r;
    }
  }

  Future<Recipe?> recipe(String id) async {
    if (_recipes.containsKey(id)) return _recipes[id];
    final r = await repo.recipe(id);
    if (r != null) _recipes[id] = r;
    return r;
  }

  Future<List<Recipe>> recipes(List<String> ids) async {
    final out = <Recipe>[];
    for (final id in ids) {
      final r = await recipe(id);
      if (r != null) out.add(r);
    }
    return out;
  }

  Future<Map<String, PantryItem>> pantryFor(Recipe r) async {
    final out = <String, PantryItem>{};
    for (final ing in r.ingredients) {
      final id = ing.pantryId;
      if (id == null) continue;
      if (!_pantry.containsKey(id)) _pantry[id] = await repo.pantryItem(id);
      final p = _pantry[id];
      if (p != null) out[id] = p;
    }
    return out;
  }
}
