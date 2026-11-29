import 'recipe.dart';

/// Filters on Country Detail / Drinks. Single-select so every combination maps to one
/// Firestore query (countryId + this filter + orderBy sortKey).
enum RecipeFilter {
  all,
  signature,
  community,
  withVideo,
  quick,
  spicy,
  vegetarian,
  drinks,
  sweet;

  String get l10nKey => 'filter_$name';

  bool matches(Recipe r) => switch (this) {
        RecipeFilter.all => true,
        RecipeFilter.signature => r.isSignature,
        RecipeFilter.community => !r.isSignature,
        RecipeFilter.withVideo => r.hasVideo,
        RecipeFilter.quick => r.isQuick,
        RecipeFilter.spicy => r.isSpicy,
        RecipeFilter.vegetarian => r.isVegetarian,
        RecipeFilter.drinks => r.isDrink,
        RecipeFilter.sweet => r.isSweet,
      };
}

class RecipeQuery {
  const RecipeQuery({
    this.countryId,
    this.kind = RecipeKind.food,
    this.filter = RecipeFilter.all,
    this.search = '',
  });

  /// null = every country.
  final String? countryId;
  final RecipeKind kind;
  final RecipeFilter filter;
  final String search;

  RecipeQuery copyWith({String? countryId, RecipeKind? kind, RecipeFilter? filter, String? search}) => RecipeQuery(
        countryId: countryId ?? this.countryId,
        kind: kind ?? this.kind,
        filter: filter ?? this.filter,
        search: search ?? this.search,
      );

  String get cacheKey => '${countryId ?? '*'}|${kind.name}|${filter.name}|${search.trim().toLowerCase()}';
}
