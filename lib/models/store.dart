import 'dart:math' as math;

/// A real shop (Firestore: stores/{id}). Seeded shops carry seedData: true.
class Store {
  const Store({
    required this.id,
    required this.name,
    required this.address,
    required this.area,
    required this.city,
    required this.country,
    this.lat,
    this.lng,
    this.phone = '',
    this.website = '',
    this.type = '',
    this.carries = const [],
    this.source = '',
    this.seedData = false,
    this.userAdded = false,
  });

  final String id;
  final String name;
  final String address;
  final String area;
  final String city;

  /// uk / us / nigeria
  final String country;
  final double? lat;
  final double? lng;
  final String phone;
  final String website;
  final String type;

  /// Ingredients the shop is known to sell (from its listing / type), lowercase.
  final List<String> carries;
  final String source;
  final bool seedData;
  final bool userAdded;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'address': address,
        'area': area,
        'city': city,
        'country': country,
        'lat': lat,
        'lng': lng,
        'phone': phone,
        'website': website,
        'type': type,
        'carries': carries,
        'source': source,
        'seedData': seedData,
        'userAdded': userAdded,
        'cityKey': city.toLowerCase(),
      };

  factory Store.fromJson(Map j) => Store(
        id: '${j['id']}',
        name: '${j['name'] ?? ''}',
        address: '${j['address'] ?? ''}',
        area: '${j['area'] ?? ''}',
        city: '${j['city'] ?? ''}',
        country: '${j['country'] ?? ''}',
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
        phone: '${j['phone'] ?? ''}',
        website: '${j['website'] ?? ''}',
        type: '${j['type'] ?? ''}',
        carries: (j['carries'] as List? ?? const []).map((e) => '$e'.toLowerCase()).toList(),
        source: '${j['source'] ?? ''}',
        seedData: j['seedData'] == true,
        userAdded: j['userAdded'] == true,
      );
}

enum StockStatus {
  inStock,
  soldOut,

  /// Last confirmation older than a day: "Last seen yesterday — Call to confirm".
  stale,

  /// No one has confirmed yet: "No live data yet. Be the first to confirm".
  unknown,
}

class PricePoint {
  const PricePoint(this.price, this.at);
  final double price;
  final DateTime at;
  Map<String, dynamic> toJson() => {'price': price, 'at': at.toIso8601String()};
  factory PricePoint.fromJson(Map j) => PricePoint((j['price'] as num).toDouble(), DateTime.tryParse('${j['at']}') ?? DateTime.now());
}

/// Live stock of one ingredient at one shop (Firestore: store_inventory/{storeId}_{ingredientId}).
/// Built only from real confirmations — never invented.
class StoreInventory {
  const StoreInventory({
    required this.storeId,
    required this.ingredientId,
    this.inStock,
    this.lastConfirmedAt,
    this.confirmCount = 0,
    this.price,
    this.currency = '',
    this.priceHistory = const [],
  });

  final String storeId;
  final String ingredientId;

  /// Latest report: true = in stock, false = sold out, null = no report yet.
  final bool? inStock;
  final DateTime? lastConfirmedAt;

  /// People who confirmed the latest status.
  final int confirmCount;
  final double? price;
  final String currency;
  final List<PricePoint> priceHistory;

  StockStatus status(DateTime now) {
    if (inStock == null || lastConfirmedAt == null) return StockStatus.unknown;
    if (now.difference(lastConfirmedAt!) > const Duration(hours: 24)) return StockStatus.stale;
    return inStock! ? StockStatus.inStock : StockStatus.soldOut;
  }

  Map<String, dynamic> toJson() => {
        'storeId': storeId,
        'ingredientId': ingredientId,
        'inStock': inStock,
        'lastConfirmedAt': lastConfirmedAt?.toIso8601String(),
        'confirmCount': confirmCount,
        'price': price,
        'currency': currency,
        'priceHistory': priceHistory.map((e) => e.toJson()).toList(),
      };

  factory StoreInventory.fromJson(Map j) => StoreInventory(
        storeId: '${j['storeId']}',
        ingredientId: '${j['ingredientId']}',
        inStock: j['inStock'] as bool?,
        lastConfirmedAt: _date(j['lastConfirmedAt']),
        confirmCount: (j['confirmCount'] as num?)?.toInt() ?? 0,
        price: (j['price'] as num?)?.toDouble(),
        currency: '${j['currency'] ?? ''}',
        priceHistory: (j['priceHistory'] as List? ?? const []).whereType<Map>().map(PricePoint.fromJson).toList(),
      );

  /// Applies one confirmation (what the Cloud Function / local store does).
  StoreInventory apply(Confirmation c) {
    final sameStatus = c.kind == ConfirmKind.price ? true : inStock == (c.kind == ConfirmKind.inStock);
    final fresh = lastConfirmedAt != null && c.at.difference(lastConfirmedAt!) < const Duration(hours: 24);
    return StoreInventory(
      storeId: storeId,
      ingredientId: ingredientId,
      inStock: c.kind == ConfirmKind.price ? (inStock ?? true) : c.kind == ConfirmKind.inStock,
      lastConfirmedAt: c.at,
      confirmCount: sameStatus && fresh ? confirmCount + 1 : 1,
      price: c.price ?? price,
      currency: c.currency.isNotEmpty ? c.currency : currency,
      priceHistory: c.price == null ? priceHistory : [...priceHistory, PricePoint(c.price!, c.at)],
    );
  }
}

DateTime? _date(Object? v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  try {
    // Firestore Timestamp
    return (v as dynamic).toDate() as DateTime;
  } catch (_) {
    return DateTime.tryParse('$v');
  }
}

enum ConfirmKind {
  inStock,
  soldOut,
  price;

  static ConfirmKind parse(Object? v) => ConfirmKind.values.firstWhere((e) => e.name == '$v', orElse: () => ConfirmKind.inStock);
}

/// One person's report (Firestore: confirmations/{id}).
class Confirmation {
  const Confirmation({
    required this.storeId,
    required this.ingredientId,
    required this.kind,
    required this.at,
    this.price,
    this.currency = '',
    this.userId = '',
  });
  final String storeId;
  final String ingredientId;
  final ConfirmKind kind;
  final DateTime at;
  final double? price;
  final String currency;
  final String userId;

  Map<String, dynamic> toJson() => {
        'storeId': storeId,
        'ingredientId': ingredientId,
        'kind': kind.name,
        'at': at.toIso8601String(),
        'price': price,
        'currency': currency,
        'userId': userId,
      };

  factory Confirmation.fromJson(Map j) => Confirmation(
        storeId: '${j['storeId']}',
        ingredientId: '${j['ingredientId']}',
        kind: ConfirmKind.parse(j['kind']),
        at: _date(j['at']) ?? DateTime.now(),
        price: (j['price'] as num?)?.toDouble(),
        currency: '${j['currency'] ?? ''}',
        userId: '${j['userId'] ?? ''}',
      );
}

/// City centres used for "distance" when we don't have the phone's GPS.
const kCityCentres = <String, (double, double)>{
  'london': (51.5072, -0.1276),
  'manchester': (53.4808, -2.2426),
  'birmingham': (52.4862, -1.8904),
  'leeds': (53.8008, -1.5491),
  'houston': (29.7604, -95.3698),
  'atlanta': (33.7490, -84.3880),
  'new york': (40.7128, -74.0060),
  'lagos': (6.5244, 3.3792),
  'abuja': (9.0765, 7.3986),
  'accra': (5.6037, -0.1870),
};

/// Area centres for shops whose exact coordinates we don't have.
const kAreaCentres = <String, (double, double)>{
  'peckham': (51.4700, -0.0690),
  'brixton': (51.4613, -0.1156),
  'dalston': (51.5462, -0.0750),
  'woolwich': (51.4900, 0.0640),
};

double distanceKm(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLng = rad(lng2 - lng1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(dLng / 2) * math.sin(dLng / 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

/// Shop position: its own coordinates, else its area's, else its city's centre.
(double, double)? storePosition(Store s) {
  if (s.lat != null && s.lng != null) return (s.lat!, s.lng!);
  return kAreaCentres[s.area.toLowerCase()] ?? kCityCentres[s.city.toLowerCase()];
}
