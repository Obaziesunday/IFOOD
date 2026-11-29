import '../models/country.dart';
import '../models/filters.dart';
import '../models/page.dart';
import '../models/pantry.dart';
import '../models/recipe.dart';

class TrendingInfo {
  const TrendingInfo({required this.city, required this.recipeIds});
  final String city;
  final List<String> recipeIds;
}

/// Source of all content. Every list method is cursor-paginated with no upper bound.
abstract class ContentRepository {
  /// Every country (used for lookups / theming). UI lists use [countriesPage].
  Future<List<Country>> countries();

  /// Paginated, searchable country list. Signature countries first, then A–Z.
  Future<PageResult<Country>> countriesPage({String search = '', String? region, Object? cursor, int limit = kPageSize});

  /// "Be the first to add a recipe" — goes to moderation, never straight into the app.
  Future<void> submitRecipe({
    required String countryId,
    required String dishName,
    required String ingredients,
    required String steps,
    required String kind,
    String? userId,
    String? authorName,
  });

  /// Recipes or drinks matching [query]; signature dishes come first.
  Future<PageResult<Recipe>> recipes(RecipeQuery query, {Object? cursor, int limit = kPageSize});

  Future<Recipe?> recipe(String id);

  Future<List<Recipe>> recipesByIds(List<String> ids) async {
    final out = <Recipe>[];
    for (final id in ids) {
      final r = await recipe(id);
      if (r != null) out.add(r);
    }
    return out;
  }

  /// Pantry Engine search across every country's ingredients.
  Future<PageResult<PantryItem>> searchPantry(String query, {Object? cursor, int limit = kPageSize});

  Future<PantryItem?> pantryItem(String id);

  Future<TrendingInfo> trending(String location);

  /// Saves (or up-votes) a request for a dish/drink we don't have yet.
  Future<void> requestDish({required String dishName, required String countryId, required String type, String? userId});

  Future<void> suggestVideo({required String recipeId, required String youtubeUrl, String? userId});
}
