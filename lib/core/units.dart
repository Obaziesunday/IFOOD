import '../models/country.dart';
import '../models/recipe.dart';

/// Unit families that can be merged on the shopping list.
enum UnitFamily { mass, volume, count, toTaste }

/// A Nigerian "milk tin" (evaporated milk tin) used as a cup measure, ≈ 160 ml.
const double kMilkTinMl = 160;
const double kCupMl = 240;

const _volumeMl = {'ml': 1.0, 'l': 1000.0, 'tsp': 5.0, 'tbsp': 15.0, 'cup': kCupMl};
const _massG = {'g': 1.0, 'kg': 1000.0};

UnitFamily familyOf(String unit) {
  if (_massG.containsKey(unit)) return UnitFamily.mass;
  if (_volumeMl.containsKey(unit)) return UnitFamily.volume;
  if (unit == 'to taste') return UnitFamily.toTaste;
  return UnitFamily.count;
}

/// Converts [amount] [unit] to the family's base unit (g or ml). Count units return as-is.
double toBase(double amount, String unit) =>
    amount * (_massG[unit] ?? _volumeMl[unit] ?? 1.0);

/// Key used to merge amounts: base unit for mass/volume, the unit itself for counts.
String mergeUnitKey(String unit) => switch (familyOf(unit)) {
      UnitFamily.mass => 'g',
      UnitFamily.volume => 'ml',
      UnitFamily.toTaste => 'to taste',
      UnitFamily.count => unit,
    };

String formatNumber(double v) {
  if (v == 0) return '0';
  final whole = v.floor();
  final frac = v - whole;
  const fracs = [(0.25, '¼'), (0.33, '⅓'), (0.5, '½'), (0.67, '⅔'), (0.75, '¾')];
  if (v < 20) {
    for (final (key, glyph) in fracs) {
      if ((frac - key).abs() < 0.04) return whole == 0 ? glyph : '$whole$glyph';
    }
    if (frac < 0.04) return '$whole';
    if (frac > 0.96) return '${whole + 1}';
    return v.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
  }
  return v.round().toString();
}

/// Rounds base-unit amounts sensibly for display (e.g. 1234 g -> 1.2 kg).
String formatBaseAmount(double amount, String baseUnit) {
  if (baseUnit == 'g' && amount >= 1000) return '${formatNumber(amount / 1000)} kg';
  if (baseUnit == 'ml' && amount >= 1000) return '${formatNumber(amount / 1000)} l';
  if (baseUnit == 'to taste') return 'to taste';
  if (baseUnit == 'piece') return '${formatNumber(amount)} pcs';
  if (baseUnit == 'g' || baseUnit == 'ml') return '${formatNumber(amount.roundToDouble())} $baseUnit';
  return '${formatNumber(amount)} $baseUnit';
}

/// Formats an ingredient amount in the requested measurement system.
/// Returns (primary, secondary) e.g. ("2 cups", "≈ 3 milk tins") or ("400 g", null).
(String, String?) formatIngredientAmount(Ingredient ing, double scale, MeasurementSystem system) {
  final amount = ing.amount * scale;
  final unit = ing.unit;
  if (unit == 'to taste') return ('to taste', null);
  if (system == MeasurementSystem.cups) {
    double? ml;
    if (_volumeMl.containsKey(unit) && unit != 'tsp' && unit != 'tbsp') {
      ml = toBase(amount, unit);
    } else if (_massG.containsKey(unit) && ing.gPerCup != null && ing.gPerCup! > 0) {
      ml = toBase(amount, unit) / ing.gPerCup! * kCupMl;
    }
    if (ml != null && ml >= 60) {
      final cups = ml / kCupMl;
      final tins = ml / kMilkTinMl;
      return ('${formatNumber(_roundQuarter(cups))} ${cups > 1.1 ? 'cups' : 'cup'}',
          '≈ ${formatNumber(_roundHalf(tins))} milk ${tins > 1.1 ? 'tins' : 'tin'}');
    }
  }
  if (system == MeasurementSystem.grams || system == MeasurementSystem.gramsSpoons) {
    if (unit == 'cup') {
      final g = ing.gPerCup != null ? amount * ing.gPerCup! : null;
      return g != null ? ('${formatNumber(g.roundToDouble())} g', null) : ('${formatNumber(amount * kCupMl)} ml', null);
    }
    if (system == MeasurementSystem.grams && (unit == 'tbsp' || unit == 'tsp') && amount * (_volumeMl[unit]!) >= 45) {
      return ('${formatNumber(toBase(amount, unit))} ml', null);
    }
  }
  final u = switch (unit) {
    'piece' => '',
    'clove' => amount > 1 ? ' cloves' : ' clove',
    'can' => amount > 1 ? ' cans' : ' can',
    'slice' => amount > 1 ? ' slices' : ' slice',
    'sprig' => amount > 1 ? ' sprigs' : ' sprig',
    'bunch' => amount > 1 ? ' bunches' : ' bunch',
    'handful' => amount > 1 ? ' handfuls' : ' handful',
    'pinch' => amount > 1 ? ' pinches' : ' pinch',
    _ => ' $unit',
  };
  final n = (unit == 'g' || unit == 'ml') && amount >= 10 ? formatNumber(amount.roundToDouble()) : formatNumber(amount);
  return ('$n$u'.trim(), null);
}

double _roundQuarter(double v) => (v * 4).round() / 4;
double _roundHalf(double v) => (v * 2).round() / 2 == 0 ? 0.5 : (v * 2).round() / 2;

/// Currency per user location.
String currencySymbol(String location) => switch (location) {
      'uk' => '£',
      'ng' => '₦',
      'gh' => 'GH₵',
      _ => r'$',
    };

String formatMoney(double v, String location) {
  final sym = currencySymbol(location);
  if (location == 'ng') {
    final s = v.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
    return '$sym$s';
  }
  return '$sym${v.toStringAsFixed(2)}';
}
