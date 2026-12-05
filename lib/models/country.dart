import 'package:flutter/painting.dart';

/// How a country's recipes are measured by default.
enum MeasurementSystem {
  /// Cups + milk tin (West Africa, Caribbean).
  cups,

  /// Grams / millilitres.
  grams,

  /// Grams plus tsp / tbsp for spices (India).
  gramsSpoons;

  static MeasurementSystem parse(String? v) => switch (v) {
        'cups' => MeasurementSystem.cups,
        'grams_spoons' => MeasurementSystem.gramsSpoons,
        _ => MeasurementSystem.grams,
      };
}

class Country {
  const Country({
    required this.id,
    required this.name,
    required this.flagEmoji,
    required this.primaryColor,
    required this.secondaryColor,
    required this.accentColor,
    required this.measurementDefault,
    required this.greeting,
    required this.greetingMeaning,
    required this.adjective,
    required this.heroEmoji,
    this.heroImageUrl = '',
    this.nameTranslations = const {},
    this.order = 0,
    this.iso2 = '',
    this.region = '',
    this.signature = false,
    this.language = '',
    this.dishCount = 0,
    this.signatureDishId,
    this.signatureDishName,
    this.showcase = const [],
  });

  final String id;
  final String name;
  final String flagEmoji;
  final Color primaryColor;
  final Color secondaryColor;
  final Color accentColor;
  final MeasurementSystem measurementDefault;
  final String greeting;
  final String greetingMeaning;

  /// "Nigerian", "Ghanaian"… used in "Search any Nigerian dish…".
  final String adjective;
  final String heroEmoji;
  final String heroImageUrl;
  final Map<String, String> nameTranslations;
  final int order;
  final String iso2;
  final String region;

  /// One of the fully-curated launch countries (Signature recipes, drinks, pantry).
  final bool signature;

  /// Main language of the greeting ("Yoruba", "French").
  final String language;

  /// Every dish + drink IFOOD has for this country.
  final int dishCount;

  /// The country's Signature (flagship) dish.
  final String? signatureDishId;
  final String? signatureDishName;

  /// The 4 dishes shown on this country's collection card (best first).
  final List<String> showcase;

  String localizedName(String lang) => nameTranslations[lang] ?? name;

  static Color _hex(String? v, Color fallback) {
    if (v == null || v.isEmpty) return fallback;
    final s = v.replaceAll('#', '');
    final n = int.tryParse(s.length == 6 ? 'FF$s' : s, radix: 16);
    return n == null ? fallback : Color(n);
  }

  factory Country.fromJson(Map<String, dynamic> j) => Country(
        id: j['id'] as String,
        name: j['name'] as String,
        flagEmoji: j['flagEmoji'] as String? ?? '🏳️',
        primaryColor: _hex(j['primaryColor'] as String?, const Color(0xFF8A4B2A)),
        secondaryColor: _hex(j['secondaryColor'] as String?, const Color(0xFFFFFFFF)),
        accentColor: _hex(j['accentColor'] as String?, const Color(0xFFE8A33D)),
        measurementDefault: MeasurementSystem.parse(j['measurementDefault'] as String?),
        greeting: j['greeting'] as String? ?? 'Welcome',
        greetingMeaning: j['greetingMeaning'] as String? ?? '',
        adjective: j['adjective'] as String? ?? j['name'] as String,
        heroEmoji: j['heroEmoji'] as String? ?? '🍲',
        heroImageUrl: j['heroImageUrl'] as String? ?? '',
        nameTranslations: (j['nameTranslations'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ?? const {},
        order: (j['order'] as num?)?.toInt() ?? 0,
        iso2: j['iso2'] as String? ?? '',
        region: j['region'] as String? ?? '',
        signature: j['signature'] == true,
        language: j['language'] as String? ?? '',
        dishCount: (j['dishCount'] as num?)?.toInt() ?? 0,
        signatureDishId: j['signatureDishId'] as String?,
        signatureDishName: j['signatureDishName'] as String?,
        showcase: [for (final x in (j['showcase'] as List? ?? const [])) '$x'],
      );
}
