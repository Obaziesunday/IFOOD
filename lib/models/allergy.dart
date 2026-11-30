/// The 14 major allergens (UK/EU list) offered in Check My Allergies, plus custom ones.
enum Allergen {
  peanuts('🥜'),
  treeNuts('🌰'),
  dairy('🥛'),
  eggs('🥚'),
  gluten('🌾'),
  soy('🫘'),
  fish('🐟'),
  shellfish('🦐'),
  sesame('⚪'),
  mustard('🟡'),
  celery('🥬'),
  lupin('🌼'),
  sulphites('🍷');

  const Allergen(this.emoji);
  final String emoji;

  String get l10nKey => 'allergen_$name';

  static Allergen? parse(String? s) {
    for (final a in Allergen.values) {
      if (a.name == s) return a;
    }
    return null;
  }
}

enum AllergySeverity { mild, severe, anaphylaxis }

enum Confidence { high, medium, low }

enum AllergyVerdict { safe, careful, unsafe }

/// One predicted ingredient of the dish being checked.
class PredictedIngredient {
  const PredictedIngredient({
    required this.name,
    required this.confidence,
    this.contains = const {},
    this.mayContain = const {},
    this.customHits = const {},
    this.note = '',
  });

  final String name;
  final Confidence confidence;

  /// Allergens this ingredient is made of (e.g. Cream → dairy).
  final Set<Allergen> contains;

  /// Allergens it often hides (e.g. Stock cube → gluten, soy, celery).
  final Set<Allergen> mayContain;

  /// The user's custom allergies found in this ingredient (lower-case).
  final Set<String> customHits;

  /// Where / why, e.g. "in sauce", "often hidden in sauce".
  final String note;
}

class AllergyFinding {
  const AllergyFinding({required this.ingredient, required this.label, required this.danger, this.allergen, this.custom});
  final PredictedIngredient ingredient;

  /// Allergen display key (Allergen) or a custom allergy name.
  final Allergen? allergen;
  final String? custom;
  final String label;

  /// true = DANGER FOR YOU; false = HIDDEN RISK.
  final bool danger;
}

class AllergyResult {
  const AllergyResult({
    required this.dish,
    required this.dishConfidence,
    required this.ingredients,
    required this.verdict,
    required this.danger,
    required this.hidden,
    required this.safe,
    required this.knownDish,
    required this.photoUnsure,
    required this.strictApplied,
    required this.fromCloud,
    this.photoGuesses = const [],
  });

  final String dish;

  /// 0..1 — how sure we are what the dish is.
  final double dishConfidence;
  final List<PredictedIngredient> ingredients;
  final AllergyVerdict verdict;
  final List<AllergyFinding> danger;
  final List<AllergyFinding> hidden;
  final List<PredictedIngredient> safe;

  /// Matched a recipe / dish we know; false = guessed from the name only.
  final bool knownDish;
  final bool photoUnsure;

  /// Anaphylaxis: "check carefully" was raised to "not safe".
  final bool strictApplied;
  final bool fromCloud;
  final List<(String, double)> photoGuesses;
}
