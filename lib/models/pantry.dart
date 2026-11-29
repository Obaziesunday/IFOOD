class PantrySwap {
  const PantrySwap({
    required this.location,
    required this.swapName,
    required this.shop,
    required this.aisle,
    required this.price,
    required this.currency,
    required this.authenticity,
    required this.note,
    this.isOriginal = false,
  });

  final String location;
  final String swapName;
  final String shop;
  final String aisle;
  final double price;
  final String currency;
  final int authenticity;
  final String note;
  final bool isOriginal;

  factory PantrySwap.fromJson(Map j) => PantrySwap(
        location: '${j['location']}',
        swapName: '${j['swapName'] ?? ''}',
        shop: '${j['shop'] ?? ''}',
        aisle: '${j['aisle'] ?? ''}',
        price: (j['price'] as num?)?.toDouble() ?? 0,
        currency: '${j['currency'] ?? ''}',
        authenticity: (j['authenticity'] as num?)?.round() ?? 0,
        note: '${j['note'] ?? ''}',
        isOriginal: j['isOriginal'] == true,
      );
}

/// One entry in the Diaspora Pantry Engine.
class PantryItem {
  const PantryItem({
    required this.id,
    required this.name,
    required this.originCountry,
    required this.aisle,
    this.aliases = const [],
    this.nameTranslations = const {},
    this.whereToFindOriginal = const {},
    this.swaps = const [],
  });

  final String id;
  final String name;
  final String originCountry;
  final String aisle;
  final List<String> aliases;
  final Map<String, String> nameTranslations;
  final Map<String, String> whereToFindOriginal;
  final List<PantrySwap> swaps;

  String localizedName(String lang) => nameTranslations[lang] ?? name;

  PantrySwap? swapFor(String location) {
    for (final s in swaps) {
      if (s.location == location) return s;
    }
    return null;
  }

  factory PantryItem.fromJson(Map<String, dynamic> j) => PantryItem(
        id: '${j['id']}',
        name: '${j['name'] ?? ''}',
        originCountry: '${j['originCountry'] ?? ''}',
        aisle: '${j['aisle'] ?? 'pantry'}',
        aliases: (j['aliases'] as List? ?? const []).map((e) => '$e').toList(),
        nameTranslations: (j['nameTranslations'] as Map? ?? const {}).map((k, v) => MapEntry('$k', '$v')),
        whereToFindOriginal:
            (j['whereToFindOriginal'] as Map? ?? const {}).map((k, v) => MapEntry('$k', '$v')),
        swaps: (j['swaps'] as List? ?? const []).whereType<Map>().map(PantrySwap.fromJson).toList(),
      );
}
