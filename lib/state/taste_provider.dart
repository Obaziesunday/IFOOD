import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/recipe.dart';

/// Onboarding cravings → initial country/tag weights.
const kCravings = <String, Map<String, double>>{
  'spicy': {'nigeria': 3, 'india': 2.8, 'ghana': 2.6, 'jamaica': 2.2, 'mexico': 2, 'tag:spicy': 3},
  'comfort': {'uk': 2, 'italy': 2, 'nigeria': 1, 'turkey': 1, 'tag:comfort': 3},
  'quick': {'mexico': 1, 'italy': 1, 'japan': 1, 'tag:quick': 3},
  'impress': {'japan': 2, 'italy': 2, 'morocco': 2, 'turkey': 1, 'tag:impressive': 3},
  'home': {'nigeria': 3, 'ghana': 2.8, 'india': 2.4, 'jamaica': 2.2, 'tag:comfort': 1},
  'healthy': {'japan': 2, 'morocco': 1.5, 'india': 1, 'tag:healthy': 3, 'tag:vegetarian': 1},
  'adventure': {'morocco': 2, 'japan': 2, 'turkey': 2, 'mexico': 1.5},
  'street': {'mexico': 2, 'nigeria': 1.5, 'turkey': 2, 'ghana': 1.5, 'tag:street-food': 3},
  'sweet': {'turkey': 1.5, 'italy': 1.5, 'tag:sweet': 3, 'tag:dessert': 2},
};

/// Learns from onboarding and post-cook ratings to reorder recommendations.
class TasteProvider extends ChangeNotifier {
  TasteProvider(this._prefs) {
    final raw = jsonDecode(_prefs.getString('taste') ?? '{}') as Map;
    _w = raw.map((k, v) => MapEntry('$k', (v as num).toDouble()));
    _lastLoved = _prefs.getString('lastLoved');
  }

  final SharedPreferences _prefs;
  late Map<String, double> _w;
  String? _lastLoved;

  double countryWeight(String id) => _w[id] ?? 0;
  double tagWeight(String tag) => _w['tag:$tag'] ?? 0;
  String? get lastLovedRecipeId => _lastLoved;
  Map<String, double> get weights => Map.unmodifiable(_w);

  void applyCravings(List<String> cravings) {
    _w.removeWhere((k, _) => true);
    for (final c in cravings) {
      kCravings[c]?.forEach((k, v) => _w[k] = (_w[k] ?? 0) + v);
    }
    _save();
  }

  /// rating: love / ok / no. spice: 1..5 (how spicy they made / want it).
  void recordCook(Recipe r, {required String rating, int? spice}) {
    final d = switch (rating) { 'love' => 2.0, 'ok' => 0.5, _ => -1.5 };
    _w[r.countryId] = (_w[r.countryId] ?? 0) + d;
    for (final t in r.tags) {
      _w['tag:$t'] = (_w['tag:$t'] ?? 0) + d * 0.6;
    }
    if (r.isDrink && r.isSweet) _w['tag:sweet-drink'] = (_w['tag:sweet-drink'] ?? 0) + d;
    if (spice != null) _w['tag:spicy'] = (_w['tag:spicy'] ?? 0) + (spice - 3) * 0.5;
    if (rating == 'love') {
      _lastLoved = r.id;
      _prefs.setString('lastLoved', r.id);
    }
    _save();
  }

  /// Score used to order recipes for this user.
  double score(Recipe r) {
    var s = countryWeight(r.countryId);
    for (final t in r.tags) {
      s += tagWeight(t) * 0.5;
    }
    if (r.isDrink && r.isSweet) s += (_w['tag:sweet-drink'] ?? 0);
    if (r.isSignature) s += 0.5;
    return s;
  }

  List<String> orderCountries(List<String> ids) {
    final idx = {for (var i = 0; i < ids.length; i++) ids[i]: i};
    return [...ids]..sort((a, b) {
        final c = countryWeight(b).compareTo(countryWeight(a));
        return c != 0 ? c : idx[a]!.compareTo(idx[b]!);
      });
  }

  /// e.g. (likes: [nigeria, spicy], dislikes: [sweet-drink])
  ({String? topCountry, String? topTag, String? dislikedTag}) summary() {
    String? topC, topT, bad;
    double bc = 0.5, bt = 0.5, bd = -0.5;
    _w.forEach((k, v) {
      if (k.startsWith('tag:')) {
        if (v > bt) (bt, topT) = (v, k.substring(4));
        if (v < bd) (bd, bad) = (v, k.substring(4));
      } else if (v > bc) {
        (bc, topC) = (v, k);
      }
    });
    return (topCountry: topC, topTag: topT, dislikedTag: bad);
  }

  void _save() {
    _prefs.setString('taste', jsonEncode(_w));
    notifyListeners();
  }
}
