import '../core/text_utils.dart';
import 'recipe.dart';

/// Who can see a Grandma Mode recipe. Private is the default.
enum FamilyPrivacy {
  private,
  family,
  community;

  static FamilyPrivacy parse(Object? v) =>
      FamilyPrivacy.values.firstWhere((e) => e.name == '$v', orElse: () => FamilyPrivacy.private);
}

/// draft → pending (sent to Mum) → verified, or changes (Mum asked for a change).
enum FamilyStatus {
  draft,
  pending,
  changes,
  verified;

  static FamilyStatus parse(Object? v) =>
      FamilyStatus.values.firstWhere((e) => e.name == '$v', orElse: () => FamilyStatus.draft);
}

/// One ingredient as Mum said it. [amount] is never blank: vague phrases become an
/// estimate with [isEstimated] = true and the words she used kept in [originalPhrase].
class FamilyIngredient {
  const FamilyIngredient({
    required this.name,
    required this.amount,
    required this.unit,
    this.isEstimated = false,
    this.originalPhrase = '',
  });

  final String name;
  final double amount;
  final String unit;
  final bool isEstimated;
  final String originalPhrase;

  FamilyIngredient copyWith({String? name, double? amount, String? unit, bool? isEstimated, String? originalPhrase}) =>
      FamilyIngredient(
        name: name ?? this.name,
        amount: amount ?? this.amount,
        unit: unit ?? this.unit,
        isEstimated: isEstimated ?? this.isEstimated,
        originalPhrase: originalPhrase ?? this.originalPhrase,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'amount': amount,
        'unit': unit,
        'isEstimated': isEstimated,
        'originalPhrase': originalPhrase,
      };

  factory FamilyIngredient.fromJson(Map j) {
    final a = (j['amount'] as num?)?.toDouble() ?? 0;
    return FamilyIngredient(
      name: '${j['name'] ?? ''}',
      // Never blank: a missing amount is an estimate of 1.
      amount: a > 0 ? a : 1,
      unit: '${j['unit'] ?? ''}'.isEmpty ? 'piece' : '${j['unit']}',
      isEstimated: j['isEstimated'] == true || a <= 0,
      originalPhrase: '${j['originalPhrase'] ?? ''}',
    );
  }
}

class FamilyStep {
  const FamilyStep({required this.order, required this.instruction, this.timerSec = 0, this.tip = ''});
  final int order;
  final String instruction;
  final int timerSec;
  final String tip;

  FamilyStep copyWith({int? order, String? instruction, int? timerSec, String? tip}) => FamilyStep(
        order: order ?? this.order,
        instruction: instruction ?? this.instruction,
        timerSec: timerSec ?? this.timerSec,
        tip: tip ?? this.tip,
      );

  Map<String, dynamic> toJson() => {'order': order, 'instruction': instruction, 'timerSec': timerSec, 'tip': tip};

  factory FamilyStep.fromJson(Map j) => FamilyStep(
        order: (j['order'] as num?)?.toInt() ?? 0,
        instruction: '${j['instruction'] ?? ''}',
        timerSec: (j['timerSec'] as num?)?.toInt() ?? 0,
        tip: '${j['tip'] ?? ''}',
      );
}

/// Output of GrandmaService.processVoiceToRecipe().
class StructuredRecipe {
  const StructuredRecipe({
    required this.title,
    required this.countryId,
    required this.ingredients,
    required this.steps,
    this.story = '',
  });
  final String title;
  final String countryId;
  final List<FamilyIngredient> ingredients;
  final List<FamilyStep> steps;
  final String story;

  bool get isEmpty => ingredients.isEmpty && steps.isEmpty;

  Map<String, dynamic> toJson() => {
        'title': title,
        'countryId': countryId,
        'ingredients': ingredients.map((e) => e.toJson()).toList(),
        'steps': steps.map((e) => e.toJson()).toList(),
        'story': story,
      };

  factory StructuredRecipe.fromJson(Map j) => StructuredRecipe(
        title: '${j['title'] ?? ''}',
        countryId: '${j['countryId'] ?? ''}',
        ingredients: (j['ingredients'] as List? ?? const []).whereType<Map>().map(FamilyIngredient.fromJson).toList(),
        steps: (j['steps'] as List? ?? const []).whereType<Map>().map(FamilyStep.fromJson).toList(),
        story: '${j['story'] ?? ''}',
      );
}

/// A recipe captured with Grandma Mode. Firestore: family_recipes/{id}.
class FamilyRecipe {
  FamilyRecipe({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.countryId,
    required this.ingredients,
    required this.steps,
    this.story = '',
    this.privacy = FamilyPrivacy.private,
    this.status = FamilyStatus.draft,
    this.mumName = '',
    this.verifiedBy = '',
    this.verifiedAt,
    this.changeNote = '',
    this.captureId = '',
    this.version = 1,
    this.authorName = '',
    required this.createdAt,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? createdAt;

  final String id;
  final String ownerId;
  String title;
  String countryId;
  List<FamilyIngredient> ingredients;
  List<FamilyStep> steps;
  String story;
  FamilyPrivacy privacy;
  FamilyStatus status;

  /// Who the recipe is sent to for approval ("Mum", "Grandma Ada"…).
  String mumName;
  String verifiedBy;
  DateTime? verifiedAt;

  /// What Mum asked to change.
  String changeNote;
  String captureId;
  int version;
  String authorName;
  final DateTime createdAt;
  DateTime updatedAt;

  bool get isVerified => status == FamilyStatus.verified;
  int get estimatedCount => ingredients.where((i) => i.isEstimated).length;

  Map<String, dynamic> toJson() => {
        'id': id,
        'ownerId': ownerId,
        'title': title,
        'countryId': countryId,
        'ingredients': ingredients.map((e) => e.toJson()).toList(),
        'steps': steps.map((e) => e.toJson()).toList(),
        'story': story,
        'privacy': privacy.name,
        'status': status.name,
        'mumName': mumName,
        'verifiedBy': verifiedBy,
        'verifiedAt': verifiedAt?.toIso8601String(),
        'changeNote': changeNote,
        'captureId': captureId,
        'version': version,
        'authorName': authorName,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'searchKeywords': tokens(title).toList(),
      };

  /// What a share link carries: no owner id, no capture id.
  Map<String, dynamic> toShareJson() => {
        'id': id,
        't': title,
        'c': countryId,
        'i': ingredients.map((e) => [e.name, e.amount, e.unit, e.isEstimated ? 1 : 0, e.originalPhrase]).toList(),
        's': steps.map((e) => [e.instruction, e.timerSec, e.tip]).toList(),
        'y': story,
        'm': mumName,
        'v': verifiedBy,
        'a': authorName,
      };

  factory FamilyRecipe.fromShareJson(Map j) => FamilyRecipe(
        id: '${j['id']}',
        ownerId: '',
        title: '${j['t'] ?? ''}',
        countryId: '${j['c'] ?? ''}',
        ingredients: [
          for (final e in (j['i'] as List? ?? const []).whereType<List>())
            FamilyIngredient(
              name: '${e[0]}',
              amount: (e.length > 1 ? e[1] as num? : null)?.toDouble() ?? 1,
              unit: e.length > 2 ? '${e[2]}' : 'piece',
              isEstimated: e.length > 3 && e[3] == 1,
              originalPhrase: e.length > 4 ? '${e[4]}' : '',
            ),
        ],
        steps: [
          for (final (n, e) in (j['s'] as List? ?? const []).whereType<List>().indexed)
            FamilyStep(order: n + 1, instruction: '${e[0]}', timerSec: e.length > 1 ? (e[1] as num).toInt() : 0, tip: e.length > 2 ? '${e[2]}' : ''),
        ],
        story: '${j['y'] ?? ''}',
        mumName: '${j['m'] ?? ''}',
        verifiedBy: '${j['v'] ?? ''}',
        status: '${j['v'] ?? ''}'.isNotEmpty ? FamilyStatus.verified : FamilyStatus.pending,
        authorName: '${j['a'] ?? ''}',
        createdAt: DateTime.now(),
      );

  factory FamilyRecipe.fromJson(Map j) {
    final created = DateTime.tryParse('${j['createdAt']}') ?? DateTime.now();
    return FamilyRecipe(
      id: '${j['id']}',
      ownerId: '${j['ownerId'] ?? ''}',
      title: '${j['title'] ?? ''}',
      countryId: '${j['countryId'] ?? ''}',
      ingredients: (j['ingredients'] as List? ?? const []).whereType<Map>().map(FamilyIngredient.fromJson).toList(),
      steps: (j['steps'] as List? ?? const []).whereType<Map>().map(FamilyStep.fromJson).toList(),
      story: '${j['story'] ?? ''}',
      privacy: FamilyPrivacy.parse(j['privacy']),
      status: FamilyStatus.parse(j['status']),
      mumName: '${j['mumName'] ?? ''}',
      verifiedBy: '${j['verifiedBy'] ?? ''}',
      verifiedAt: j['verifiedAt'] == null ? null : DateTime.tryParse('${j['verifiedAt']}'),
      changeNote: '${j['changeNote'] ?? ''}',
      captureId: '${j['captureId'] ?? ''}',
      version: (j['version'] as num?)?.toInt() ?? 1,
      authorName: '${j['authorName'] ?? ''}',
      createdAt: created,
      updatedAt: DateTime.tryParse('${j['updatedAt']}') ?? created,
    );
  }

  /// As a normal recipe, so Cook Mode can cook it step by step.
  Recipe toRecipe() => Recipe(
        id: 'family-$id',
        countryId: countryId,
        title: title,
        slug: 'family-$id',
        story: story,
        type: RecipeType.community,
        servings: 4,
        cookMin: steps.fold<int>(0, (a, s) => a + s.timerSec) ~/ 60,
        ingredients: [
          for (final i in ingredients)
            Ingredient(key: i.name.toLowerCase(), name: i.name, amount: i.amount, unit: i.unit, aisle: 'pantry'),
        ],
        steps: [
          for (final s in steps) RecipeStep(order: s.order, instruction: s.instruction, timerSec: s.timerSec, tip: s.tip),
        ],
      );
}

/// Firestore: voice_captures/{id}. The raw recording behind a family recipe.
class VoiceCapture {
  const VoiceCapture({
    required this.id,
    required this.ownerId,
    required this.mode,
    required this.durationSec,
    required this.transcript,
    required this.language,
    required this.createdAt,
    this.audioPath = '',
    this.videoPath = '',
  });

  final String id;
  final String ownerId;

  /// live / upload / interview
  final String mode;
  final int durationSec;
  final String transcript;
  final String language;
  final DateTime createdAt;
  final String audioPath;
  final String videoPath;

  Map<String, dynamic> toJson() => {
        'id': id,
        'ownerId': ownerId,
        'mode': mode,
        'durationSec': durationSec,
        'transcript': transcript,
        'language': language,
        'audioPath': audioPath,
        'videoPath': videoPath,
        'createdAt': createdAt.toIso8601String(),
      };
}
