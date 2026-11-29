enum MealType { lunch, dinner }

class PlannedMeal {
  const PlannedMeal({required this.day, required this.mealType, required this.recipeId, this.servings});

  /// 0 = Monday … 6 = Sunday.
  final int day;
  final MealType mealType;
  final String recipeId;
  final int? servings;

  String get slotKey => '$day-${mealType.name}';

  Map<String, dynamic> toJson() =>
      {'day': day, 'mealType': mealType.name, 'recipeId': recipeId, if (servings != null) 'servings': servings};

  factory PlannedMeal.fromJson(Map j) => PlannedMeal(
        day: (j['day'] as num).toInt(),
        mealType: j['mealType'] == 'lunch' ? MealType.lunch : MealType.dinner,
        recipeId: '${j['recipeId']}',
        servings: (j['servings'] as num?)?.toInt(),
      );
}

class CookSessionRecord {
  CookSessionRecord({
    required this.id,
    required this.recipeId,
    required this.recipeTitle,
    required this.countryId,
    required this.startTime,
    this.endTime,
    this.photoChecks = const [],
    this.rating,
    this.spiceRating,
    this.videoWatched = false,
  });

  final String id;
  final String recipeId;
  final String recipeTitle;
  final String countryId;
  final DateTime startTime;
  DateTime? endTime;
  List<String> photoChecks;

  /// love / ok / no
  String? rating;
  int? spiceRating;
  bool videoWatched;

  Map<String, dynamic> toJson() => {
        'id': id,
        'recipeId': recipeId,
        'recipeTitle': recipeTitle,
        'countryId': countryId,
        'startTime': startTime.toIso8601String(),
        'endTime': endTime?.toIso8601String(),
        'photoChecks': photoChecks,
        'rating': rating,
        'spiceRating': spiceRating,
        'videoWatched': videoWatched,
      };

  factory CookSessionRecord.fromJson(Map j) => CookSessionRecord(
        id: '${j['id']}',
        recipeId: '${j['recipeId']}',
        recipeTitle: '${j['recipeTitle'] ?? ''}',
        countryId: '${j['countryId'] ?? ''}',
        startTime: DateTime.tryParse('${j['startTime']}') ?? DateTime.now(),
        endTime: j['endTime'] == null ? null : DateTime.tryParse('${j['endTime']}'),
        photoChecks: (j['photoChecks'] as List? ?? const []).map((e) => '$e').toList(),
        rating: j['rating'] as String?,
        spiceRating: (j['spiceRating'] as num?)?.toInt(),
        videoWatched: j['videoWatched'] == true,
      );
}
