import '../core/text_utils.dart';
import 'recipe.dart';

/// The cook's Taste DNA (Firestore: taste_profiles/{uid}). Learned after each cook
/// from the feedback sheet and Cook Mode telemetry — never asked for in a form.
class TasteDna {
  const TasteDna({
    this.spice = 5,
    this.salt = 5,
    this.thickness = 'normal',
    this.oil = 'normal',
    this.authenticity = 90,
    this.stoveType = 'electric',
    this.skillLevel = 'beginner',
    this.cooks = 0,
  });

  /// 1..10
  final double spice;

  /// 1..10
  final double salt;

  /// thin / normal / thick
  final String thickness;

  /// less / normal / more
  final String oil;

  /// 0..100 %
  final int authenticity;

  /// gas / electric / induction
  final String stoveType;

  /// beginner / intermediate / confident
  final String skillLevel;
  final int cooks;

  static const defaults = TasteDna();

  bool get isDefault =>
      spice == 5 && salt == 5 && thickness == 'normal' && oil == 'normal' && authenticity == 90 && stoveType == 'electric';

  TasteDna copyWith({double? spice, double? salt, String? thickness, String? oil, int? authenticity, String? stoveType, String? skillLevel, int? cooks}) =>
      TasteDna(
        spice: (spice ?? this.spice).clamp(1, 10).toDouble(),
        salt: (salt ?? this.salt).clamp(1, 10).toDouble(),
        thickness: thickness ?? this.thickness,
        oil: oil ?? this.oil,
        authenticity: (authenticity ?? this.authenticity).clamp(0, 100),
        stoveType: stoveType ?? this.stoveType,
        skillLevel: skillLevel ?? this.skillLevel,
        cooks: cooks ?? this.cooks,
      );

  Map<String, dynamic> toJson() => {
        'spice': spice,
        'salt': salt,
        'thickness': thickness,
        'oil': oil,
        'authenticity': authenticity,
        'stoveType': stoveType,
        'skillLevel': skillLevel,
        'cooks': cooks,
      };

  factory TasteDna.fromJson(Map j) => TasteDna(
        spice: (j['spice'] as num?)?.toDouble() ?? 5,
        salt: (j['salt'] as num?)?.toDouble() ?? 5,
        thickness: '${j['thickness'] ?? 'normal'}',
        oil: '${j['oil'] ?? 'normal'}',
        authenticity: (j['authenticity'] as num?)?.toInt() ?? 90,
        stoveType: '${j['stoveType'] ?? 'electric'}',
        skillLevel: '${j['skillLevel'] ?? 'beginner'}',
        cooks: (j['cooks'] as num?)?.toInt() ?? 0,
      );

  /// Learns from the 10-second feedback sheet.
  /// [spiceFeel] / [saltFeel]: -2 (needed much more) … 0 (just right) … +2 (far too much).
  /// [thickFeel]: -1 too thin, 0 right, +1 too thick.
  TasteDna learn({required double spiceFeel, required double saltFeel, required int thickFeel, int swaps = 0, String? stove}) {
    final n = cooks + 1;
    final skill = n >= 15 ? 'confident' : (n >= 5 ? 'intermediate' : 'beginner');
    var thick = thickness;
    if (thickFeel < 0) thick = thickness == 'thin' ? 'normal' : 'thick';
    if (thickFeel > 0) thick = thickness == 'thick' ? 'normal' : 'thin';
    return copyWith(
      spice: spice - spiceFeel * 0.8,
      salt: salt - saltFeel * 0.6,
      thickness: thick,
      authenticity: authenticity - swaps * 3 + (swaps == 0 ? 1 : 0),
      stoveType: stove,
      skillLevel: skill,
      cooks: n,
    );
  }
}

/// What the app learnt about one recipe from previous cooks (telemetry).
class RecipeInsight {
  const RecipeInsight({this.confusingSteps = const {}, this.timerExtensions = const {}, this.extraSec = const {}});

  /// Steps where the cook paused for over 2 minutes.
  final Set<int> confusingSteps;

  /// Step → how many times its timer was extended (over all cooks).
  final Map<int, int> timerExtensions;

  /// Step → total seconds added.
  final Map<int, int> extraSec;

  /// Two or more extensions → next time we show a hint and add the time.
  bool needsHint(int step) => (timerExtensions[step] ?? 0) >= 2;
  int averageExtraSec(int step) {
    final n = timerExtensions[step] ?? 0;
    return n == 0 ? 0 : (extraSec[step] ?? 0) ~/ n;
  }

  Map<String, dynamic> toJson() => {
        'confusing': confusingSteps.toList(),
        'ext': timerExtensions.map((k, v) => MapEntry('$k', v)),
        'sec': extraSec.map((k, v) => MapEntry('$k', v)),
      };

  factory RecipeInsight.fromJson(Map j) => RecipeInsight(
        confusingSteps: (j['confusing'] as List? ?? const []).map((e) => (e as num).toInt()).toSet(),
        timerExtensions: (j['ext'] as Map? ?? const {}).map((k, v) => MapEntry(int.parse('$k'), (v as num).toInt())),
        extraSec: (j['sec'] as Map? ?? const {}).map((k, v) => MapEntry(int.parse('$k'), (v as num).toInt())),
      );
}

const _hot = ['scotch bonnet', 'habanero', 'chilli', 'chili', 'chile', 'cayenne', 'bird\'s eye', 'jalapeno', 'jalapeño', 'pepper flakes', 'hot pepper', 'ata rodo', 'pepper soup spice', 'harissa', 'gochujang', 'piri piri', 'peri peri', 'suya spice', 'yaji'];
const _salty = ['salt', 'stock cube', 'bouillon', 'maggi', 'knorr', 'soy sauce', 'fish sauce'];
const _oily = ['oil', 'palm oil', 'ghee', 'butter'];
const _liquid = ['water', 'stock', 'broth'];
const _simmer = ['simmer', 'boil', 'cook', 'stew', 'reduce', 'fry', 'bake', 'roast'];

bool _isHot(String n) {
  final s = normalize(n);
  if (s.contains('bell pepper') || s.contains('sweet pepper') || s.contains('black pepper') || s.contains('paprika')) return false;
  return _hot.any(s.contains);
}

bool _has(List<String> words, String n) {
  final s = normalize(n);
  return words.any((w) => s == w || s.contains(w));
}

double _round(double v, String unit) {
  final count = const {'piece', 'pieces', 'cube', 'cubes', 'whole', 'clove', 'cloves', '', 'pc'}.contains(unit.toLowerCase());
  if (count) return v < 0.5 ? 0.5 : (v * 2).round() / 2;
  if (v >= 10) return v.roundToDouble();
  return (v * 4).round() / 4;
}

/// "Your Version": the recipe adjusted to the cook's Taste DNA and past cooks.
/// e.g. 2 scotch bonnets → 3 for a spice-7 cook; simmer 20 min → 22 min on an electric hob.
Recipe personalise(Recipe r, TasteDna dna, {RecipeInsight? insight}) {
  final spiceF = dna.spice / 5;
  final saltF = 0.6 + dna.salt / 12.5; // 5 → 1.0
  final oilF = switch (dna.oil) { 'less' => 0.7, 'more' => 1.25, _ => 1.0 };
  final liquidF = switch (dna.thickness) { 'thick' => 0.85, 'thin' => 1.15, _ => 1.0 };
  final stoveF = switch (dna.stoveType) { 'electric' => 1.1, 'induction' => 0.9, _ => 1.0 };
  final ingredients = [
    for (final i in r.ingredients)
      () {
        double f = 1;
        if (_isHot(i.name)) {
          f = spiceF;
        } else if (_has(_salty, i.name)) {
          f = saltF;
        } else if (_has(_oily, i.name)) {
          f = oilF;
        } else if (_has(_liquid, i.name)) {
          f = liquidF;
        }
        if (f == 1 || i.amount <= 0) return i;
        return Ingredient(
          key: i.key,
          name: i.name,
          amount: _round(i.amount * f, i.unit),
          unit: i.unit,
          aisle: i.aisle,
          pantryId: i.pantryId,
          gPerCup: i.gPerCup,
          optional: i.optional,
          nutrition: i.nutrition,
          cost: i.cost,
          nameTranslations: i.nameTranslations,
        );
      }(),
  ];
  final steps = [
    for (final (n, s) in r.steps.indexed)
      () {
        var sec = s.timerSec;
        final heat = _simmer.any(normalize(s.instruction).contains);
        if (sec > 0 && heat) sec = (sec * stoveF / 60).round() * 60;
        if (sec > 0 && dna.thickness == 'thick' && normalize(s.instruction).contains('simmer')) sec += 120;
        final extra = insight?.needsHint(n) == true ? insight!.averageExtraSec(n) : 0;
        sec += extra;
        if (sec == s.timerSec) return s;
        return RecipeStep(
          order: s.order,
          instruction: s.instruction,
          chefInstruction: s.chefInstruction,
          timerSec: sec,
          tip: s.tip,
          imageUrl: s.imageUrl,
          alerts: s.alerts,
          videoTimestampSec: s.videoTimestampSec,
          translations: s.translations,
        );
      }(),
  ];
  return Recipe(
    id: r.id,
    countryId: r.countryId,
    title: r.title,
    slug: r.slug,
    emoji: r.emoji,
    imageUrl: r.imageUrl,
    imageCredit: r.imageCredit,
    imageSource: r.imageSource,
    difficulty: r.difficulty,
    prepMin: r.prepMin,
    cookMin: r.cookMin,
    servings: r.servings,
    story: r.story,
    description: r.description,
    verifiedBy: r.verifiedBy,
    type: r.type,
    kind: r.kind,
    category: r.category,
    tags: r.tags,
    aliases: r.aliases,
    spiceLevel: r.spiceLevel,
    ingredients: ingredients,
    steps: steps,
    nutrition: r.nutrition,
    translations: r.translations,
    relatedRecipeIds: r.relatedRecipeIds,
    video: r.video,
    isHot: r.isHot,
    isAlcoholFree: r.isAlcoholFree,
  );
}

/// Lines that differ between the original and "Your Version" ("3 scotch bonnet (was 2)").
List<(String what, String was, String now)> personalDiff(Recipe original, Recipe mine) {
  final out = <(String, String, String)>[];
  for (var i = 0; i < original.ingredients.length && i < mine.ingredients.length; i++) {
    final a = original.ingredients[i], b = mine.ingredients[i];
    if (a.amount != b.amount) out.add((a.name, _num(a.amount), _num(b.amount)));
  }
  for (var i = 0; i < original.steps.length && i < mine.steps.length; i++) {
    final a = original.steps[i], b = mine.steps[i];
    if (a.timerSec != b.timerSec) out.add(('#${i + 1}', '${a.timerSec ~/ 60}', '${b.timerSec ~/ 60}'));
  }
  return out;
}

String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(v * 4 == (v * 4).round() ? 2 : 1).replaceAll(RegExp(r'0+$'), '');
