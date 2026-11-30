enum RecipeType {
  signature,
  community;

  static RecipeType parse(String? v) => v == 'community' ? RecipeType.community : RecipeType.signature;
}

enum RecipeKind { food, drink }

enum Difficulty {
  beginner,
  intermediate,
  chef;

  static Difficulty parse(String? v) => switch (v) {
        'chef' => Difficulty.chef,
        'intermediate' => Difficulty.intermediate,
        _ => Difficulty.beginner,
      };
}

double _d(Object? v, [double fallback = 0]) => v is num ? v.toDouble() : (double.tryParse('$v') ?? fallback);
int _i(Object? v, [int fallback = 0]) => v is num ? v.toInt() : (int.tryParse('$v') ?? fallback);
Map<String, String> _strMap(Object? v) =>
    v is Map ? v.map((k, val) => MapEntry('$k', '$val')) : const <String, String>{};
List<String> _strList(Object? v) => v is List ? v.map((e) => '$e').toList() : const <String>[];

class Nutrition {
  const Nutrition({this.kcal = 0, this.protein = 0, this.carbs = 0, this.fat = 0});

  final double kcal;
  final double protein;
  final double carbs;
  final double fat;

  static const zero = Nutrition();

  bool get isEmpty => kcal == 0 && protein == 0 && carbs == 0 && fat == 0;

  Nutrition operator +(Nutrition o) =>
      Nutrition(kcal: kcal + o.kcal, protein: protein + o.protein, carbs: carbs + o.carbs, fat: fat + o.fat);

  Nutrition scale(double f) => Nutrition(kcal: kcal * f, protein: protein * f, carbs: carbs * f, fat: fat * f);

  factory Nutrition.fromJson(Object? j) {
    if (j is! Map) return Nutrition.zero;
    return Nutrition(kcal: _d(j['kcal']), protein: _d(j['protein']), carbs: _d(j['carbs']), fat: _d(j['fat']));
  }
}

class Ingredient {
  const Ingredient({
    required this.key,
    required this.name,
    required this.amount,
    required this.unit,
    required this.aisle,
    this.pantryId,
    this.gPerCup,
    this.optional = false,
    this.nutrition,
    this.cost = const {},
    this.nameTranslations = const {},
  });

  final String key;
  final String name;
  final double amount;
  final String unit;
  final String aisle;
  final String? pantryId;
  final double? gPerCup;
  final bool optional;

  /// Nutrition for [amount] (whole recipe), if known.
  final Nutrition? nutrition;

  /// Static cost of [amount] keyed by location (uk/us/ng/gh).
  final Map<String, double> cost;
  final Map<String, String> nameTranslations;

  String localizedName(String lang) => nameTranslations[lang] ?? name;

  factory Ingredient.fromJson(Map<String, dynamic> j) {
    final name = '${j['name'] ?? ''}';
    return Ingredient(
      key: '${j['key'] ?? _slug(name)}',
      name: name,
      amount: _d(j['amount']),
      unit: '${j['unit'] ?? 'piece'}',
      aisle: '${j['aisle'] ?? 'pantry'}',
      pantryId: (j['pantryId'] as String?)?.isEmpty == true ? null : j['pantryId'] as String?,
      gPerCup: j['gPerCup'] == null ? null : _d(j['gPerCup']),
      optional: j['optional'] == true,
      nutrition: j['nutrition'] == null ? null : Nutrition.fromJson(j['nutrition']),
      cost: j['cost'] is Map ? (j['cost'] as Map).map((k, v) => MapEntry('$k', _d(v))) : const {},
      nameTranslations: _strMap(j['nameTranslations']),
    );
  }
}

String _slug(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

class StepAlert {
  const StepAlert({required this.atSec, required this.message});
  final int atSec;
  final String message;
}

class StepTranslation {
  const StepTranslation({this.instruction, this.chefInstruction, this.tip, this.alerts = const []});
  final String? instruction;
  final String? chefInstruction;
  final String? tip;
  final List<String> alerts;

  factory StepTranslation.fromJson(Object? j) {
    if (j is! Map) return const StepTranslation();
    return StepTranslation(
      instruction: j['instruction'] as String?,
      chefInstruction: j['chefInstruction'] as String?,
      tip: j['tip'] as String?,
      alerts: _strList(j['alerts']),
    );
  }
}

class RecipeStep {
  const RecipeStep({
    required this.order,
    required this.instruction,
    this.chefInstruction = '',
    this.timerSec = 0,
    this.tip = '',
    this.imageUrl = '',
    this.alerts = const [],
    this.videoTimestampSec,
    this.translations = const {},
  });

  final int order;
  final String instruction;
  final String chefInstruction;
  final int timerSec;
  final String tip;
  final String imageUrl;
  final List<StepAlert> alerts;
  final int? videoTimestampSec;
  final Map<String, StepTranslation> translations;

  String text(String lang, {bool chef = false}) {
    final t = translations[lang];
    if (chef) {
      return (t?.chefInstruction?.isNotEmpty == true ? t!.chefInstruction : null) ??
          (chefInstruction.isNotEmpty ? chefInstruction : text(lang));
    }
    return (t?.instruction?.isNotEmpty == true ? t!.instruction : null) ?? instruction;
  }

  String tipText(String lang) => (translations[lang]?.tip?.isNotEmpty == true) ? translations[lang]!.tip! : tip;

  String alertText(int index, String lang) {
    final t = translations[lang]?.alerts;
    if (t != null && index < t.length && t[index].isNotEmpty) return t[index];
    return alerts[index].message;
  }

  factory RecipeStep.fromJson(Map<String, dynamic> j) => RecipeStep(
        order: _i(j['order'], 1),
        instruction: '${j['instruction'] ?? ''}',
        chefInstruction: '${j['chefInstruction'] ?? ''}',
        timerSec: _i(j['timerSec']),
        tip: '${j['tip'] ?? ''}',
        imageUrl: '${j['imageUrl'] ?? ''}',
        alerts: (j['alerts'] as List? ?? const [])
            .whereType<Map>()
            .map((a) => StepAlert(atSec: _i(a['atSec']), message: '${a['message'] ?? ''}'))
            .toList(),
        videoTimestampSec: j['videoTimestampSec'] == null ? null : _i(j['videoTimestampSec']),
        translations: (j['translations'] as Map? ?? const {})
            .map((k, v) => MapEntry('$k', StepTranslation.fromJson(v))),
      );
}

class VideoChapter {
  const VideoChapter({required this.label, required this.sec});
  final String label;
  final int sec;
}

/// YouTube video attached to a recipe. Absent ⇒ the UI hides the video section.
class VideoInfo {
  const VideoInfo({
    required this.youtubeVideoId,
    this.youtubeUrl = '',
    this.videoTitle = '',
    this.videoCreator = '',
    this.videoChannelUrl = '',
    this.videoDurationSec,
    this.videoLanguage = '',
    this.chapters = const [],
  });

  final String youtubeVideoId;
  final String youtubeUrl;
  final String videoTitle;
  final String videoCreator;
  final String videoChannelUrl;
  final int? videoDurationSec;
  final String videoLanguage;
  final List<VideoChapter> chapters;

  String get watchUrl =>
      youtubeUrl.isNotEmpty ? youtubeUrl : 'https://www.youtube.com/watch?v=$youtubeVideoId';
  String get thumbnailUrl => 'https://img.youtube.com/vi/$youtubeVideoId/hqdefault.jpg';

  /// Returns null when there is no usable id.
  static VideoInfo? fromJson(Map<String, dynamic> j) {
    final id = '${j['youtubeVideoId'] ?? ''}'.trim();
    if (id.isEmpty || id == 'null') return null;
    return VideoInfo(
      youtubeVideoId: id,
      youtubeUrl: '${j['youtubeUrl'] ?? ''}',
      videoTitle: '${j['videoTitle'] ?? ''}',
      videoCreator: '${j['videoCreator'] ?? ''}',
      videoChannelUrl: '${j['videoChannelUrl'] ?? ''}',
      videoDurationSec: j['videoDurationSec'] == null ? null : _i(j['videoDurationSec']),
      videoLanguage: '${j['videoLanguage'] ?? ''}',
      chapters: (j['chapters'] as List? ?? const [])
          .whereType<Map>()
          .map((c) => VideoChapter(label: '${c['label']}', sec: _i(c['sec'])))
          .toList(),
    );
  }
}

class VerifiedBy {
  const VerifiedBy({required this.name, required this.from});
  final String name;
  final String from;
}

class Recipe {
  const Recipe({
    required this.id,
    required this.countryId,
    required this.title,
    required this.slug,
    this.emoji = '🍲',
    this.imageUrl = '',
    this.imageCredit = '',
    this.imageSource = '',
    this.difficulty = Difficulty.beginner,
    this.prepMin = 0,
    this.cookMin = 0,
    this.servings = 2,
    this.story = '',
    this.description = '',
    this.verifiedBy,
    this.type = RecipeType.signature,
    this.kind = RecipeKind.food,
    this.category = 'main',
    this.tags = const [],
    this.aliases = const [],
    this.spiceLevel = 0,
    this.ingredients = const [],
    this.steps = const [],
    this.nutrition = Nutrition.zero,
    this.translations = const {},
    this.relatedRecipeIds = const [],
    this.video,
    this.isHot = false,
    this.isAlcoholFree = true,
  });

  final String id;
  final String countryId;
  final String title;
  final String slug;
  final String emoji;
  final String imageUrl;

  /// Photo credit ("Photo: Jane Doe, CC BY-SA 4.0, Wikimedia Commons") and its source page.
  final String imageCredit;
  final String imageSource;
  final Difficulty difficulty;
  final int prepMin;
  final int cookMin;
  final int servings;
  final String story;
  final String description;
  final VerifiedBy? verifiedBy;
  final RecipeType type;
  final RecipeKind kind;
  final String category;
  final List<String> tags;
  final List<String> aliases;
  final int spiceLevel;
  final List<Ingredient> ingredients;
  final List<RecipeStep> steps;

  /// Per serving, as declared in the data (fallback when ingredients lack nutrition).
  final Nutrition nutrition;

  /// lang -> {title, storySummary}
  final Map<String, Map<String, String>> translations;
  final List<String> relatedRecipeIds;
  final VideoInfo? video;
  final bool isHot;
  final bool isAlcoholFree;

  int get totalMin => prepMin + cookMin;
  bool get hasVideo => video != null;
  bool get isDrink => kind == RecipeKind.drink;
  bool get isSignature => type == RecipeType.signature;
  bool get isQuick => totalMin > 0 && totalMin <= 30 || tags.contains('quick');
  bool get isSpicy => spiceLevel >= 3 || tags.contains('spicy');
  bool get isVegetarian => tags.contains('vegetarian') || tags.contains('vegan');
  bool get isSweet => tags.contains('sweet') || tags.contains('dessert') || category == 'dessert';

  String localizedTitle(String lang) => translations[lang]?['title'] ?? title;
  String? storySummary(String lang) => translations[lang]?['storySummary'];

  factory Recipe.fromJson(Map<String, dynamic> j) {
    final kind = (j['kind'] == 'drink' || j['category'] == 'drink') ? RecipeKind.drink : RecipeKind.food;
    final vb = j['verifiedBy'];
    return Recipe(
      id: '${j['id']}',
      countryId: '${j['countryId']}',
      title: '${j['title'] ?? ''}',
      slug: '${j['slug'] ?? ''}',
      emoji: '${j['emoji'] ?? (kind == RecipeKind.drink ? '🥤' : '🍲')}',
      imageUrl: '${j['imageUrl'] ?? ''}',
      imageCredit: '${j['imageCredit'] ?? ''}',
      imageSource: '${j['imageSource'] ?? ''}',
      difficulty: Difficulty.parse(j['difficulty'] as String?),
      prepMin: _i(j['prepMin']),
      cookMin: _i(j['cookMin']),
      servings: _i(j['servings'], 2).clamp(1, 50),
      story: '${j['story'] ?? ''}',
      description: '${j['description'] ?? ''}',
      verifiedBy: vb is Map && '${vb['name'] ?? ''}'.isNotEmpty
          ? VerifiedBy(name: '${vb['name']}', from: '${vb['from'] ?? ''}')
          : null,
      type: RecipeType.parse(j['type'] as String?),
      kind: kind,
      category: '${j['category'] ?? 'main'}',
      tags: _strList(j['tags']),
      aliases: _strList(j['aliases']),
      spiceLevel: _i(j['spiceLevel']),
      ingredients: (j['ingredients'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Ingredient.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      steps: (j['steps'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => RecipeStep.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      nutrition: Nutrition.fromJson(j['nutrition']),
      translations: (j['translations'] as Map? ?? const {}).map((k, v) => MapEntry('$k', _strMap(v))),
      relatedRecipeIds: _strList(j['relatedRecipeIds']),
      video: VideoInfo.fromJson(j),
      isHot: j['isHot'] == true,
      isAlcoholFree: j['isAlcoholFree'] != false,
    );
  }
}
