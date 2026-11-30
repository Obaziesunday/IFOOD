import 'dart:math' as math;

import '../models/recipe.dart';
import '../state/taste_provider.dart';
import 'allergy_checker.dart';
import 'fridge_matcher.dart' show covers, isStaple;

/// "96% Match": how well a dish fits THIS cook — their tastes (onboarding + ratings) and what
/// they have in their fridge / pantry. Never shown for a dish with one of their allergens
/// (returns null). Bounded 50–99: it is a fit score, not a rating.
int? matchPercent(Recipe r, TasteProvider taste, {Iterable<String> have = const [], AllergyProfile? allergies}) {
  var penalty = 0;
  if (allergies != null && !allergies.isEmpty) {
    final hits = AllergyChecker.recipeHits(r, allergies);
    if (hits.definite.isNotEmpty || (allergies.strict && hits.possible.isNotEmpty)) return null;
    if (hits.possible.isNotEmpty) penalty = 8;
  }
  final t = 1 - math.exp(-math.max(0, taste.score(r)) / 4);
  final needed = r.ingredients.where((i) => !i.optional && !isStaple(i)).toList();
  final haves = have.toList();
  final p = needed.isEmpty || haves.isEmpty ? 0.0 : needed.where((i) => haves.any((h) => covers(h, i.name))).length / needed.length;
  return (62 + 25 * t + 12 * p - penalty).round().clamp(50, 99);
}
