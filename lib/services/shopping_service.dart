import '../core/text_utils.dart';
import '../core/units.dart';
import '../models/pantry.dart';
import '../models/recipe.dart';

/// Default static cost per ingredient line by aisle when a recipe doesn't carry costs.
const kAisleDefaultCost = <String, Map<String, double>>{
  'produce': {'uk': 0.8, 'us': 1.0, 'ng': 500, 'gh': 6},
  'meat': {'uk': 4.0, 'us': 5.0, 'ng': 3500, 'gh': 45},
  'fish': {'uk': 3.5, 'us': 4.5, 'ng': 3000, 'gh': 35},
  'spices': {'uk': 0.4, 'us': 0.5, 'ng': 200, 'gh': 3},
  'pantry': {'uk': 1.0, 'us': 1.2, 'ng': 800, 'gh': 9},
  'dairy': {'uk': 1.2, 'us': 1.5, 'ng': 1000, 'gh': 12},
  'drinks': {'uk': 1.0, 'us': 1.2, 'ng': 600, 'gh': 7},
  'bakery': {'uk': 1.0, 'us': 1.5, 'ng': 700, 'gh': 8},
  'frozen': {'uk': 2.0, 'us': 2.5, 'ng': 1800, 'gh': 18},
};

const kAisleOrder = ['produce', 'meat', 'fish', 'spices', 'pantry', 'dairy', 'drinks', 'bakery', 'frozen'];

/// Static price table location — "other" uses US prices.
String priceLocation(String location) => const {'uk', 'us', 'ng', 'gh'}.contains(location) ? location : 'us';

class ShoppingLine {
  ShoppingLine({required this.key, required this.name, required this.aisle, this.swapNote});

  final String key;
  String name;
  final String aisle;
  String? swapNote;

  /// merge unit key (g / ml / piece / clove…) -> amount
  final Map<String, double> amounts = {};
  double cost = 0;
  final Set<String> recipeTitles = {};

  String amountLabel([double multiplier = 1]) {
    final parts = amounts.entries.map((e) => formatBaseAmount(e.value * multiplier, e.key)).toList();
    return parts.join(' + ');
  }
}

class ShoppingRecipeInput {
  const ShoppingRecipeInput(this.recipe, this.servings);
  final Recipe recipe;
  final int servings;
}

/// Merges every ingredient of the planned recipes into one list grouped by aisle.
/// "2 onions + 3 onions = 5 onions"; 500 g + 1 kg = 1.5 kg.
class ShoppingListBuilder {
  static Map<String, List<ShoppingLine>> build({
    required List<ShoppingRecipeInput> inputs,
    required String location,
    Map<String, PantryItem> pantry = const {},
    bool applySwaps = true,
    String lang = 'en',
  }) {
    final loc = priceLocation(location);
    final lines = <String, ShoppingLine>{};
    for (final input in inputs) {
      final r = input.recipe;
      final scale = input.servings / r.servings;
      for (final ing in r.ingredients) {
        if (ing.optional) continue;
        final p = ing.pantryId == null ? null : pantry[ing.pantryId];
        final swap = applySwaps ? p?.swapFor(location) : null;
        final useSwap = swap != null && !swap.isOriginal && p!.originCountry != _countryFor(location);
        final key = ing.pantryId ?? 'name:${_singular(normalize(ing.name))}';
        final displayName = useSwap ? swap.swapName : ing.localizedName(lang);
        final line = lines.putIfAbsent(key, () => ShoppingLine(key: key, name: displayName, aisle: ing.aisle));
        if (useSwap) line.swapNote = 'for ${ing.name}';
        final uk = mergeUnitKey(ing.unit);
        final amount = uk == 'to taste' ? 0.0 : toBase(ing.amount * scale, ing.unit);
        line.amounts[uk] = (line.amounts[uk] ?? 0) + amount;
        final c = ing.cost[loc] ?? kAisleDefaultCost[ing.aisle]?[loc] ?? 0;
        line.cost += c * scale;
        line.recipeTitles.add(r.title);
      }
    }
    final grouped = <String, List<ShoppingLine>>{};
    for (final l in lines.values) {
      grouped.putIfAbsent(l.aisle, () => []).add(l);
    }
    for (final g in grouped.values) {
      g.sort((a, b) => a.name.compareTo(b.name));
    }
    return {for (final a in [...kAisleOrder, ...grouped.keys.where((k) => !kAisleOrder.contains(k))]) if (grouped[a] != null) a: grouped[a]!};
  }

  static String? _countryFor(String location) => const {'ng': 'nigeria', 'gh': 'ghana', 'uk': 'uk'}[location];

  static String _singular(String s) {
    if (s.endsWith('oes')) return s.substring(0, s.length - 2);
    if (s.endsWith('ies')) return '${s.substring(0, s.length - 3)}y';
    if (s.endsWith('s') && !s.endsWith('ss')) return s.substring(0, s.length - 1);
    return s;
  }

  static String toText(Map<String, List<ShoppingLine>> list, {required String title, String Function(String aisle)? aisleLabel, Set<String> checked = const {}, Map<String, double> multipliers = const {}}) {
    final b = StringBuffer('$title\n');
    list.forEach((aisle, lines) {
      b.writeln('\n${(aisleLabel?.call(aisle) ?? aisle).toUpperCase()}');
      for (final l in lines) {
        b.writeln('${checked.contains(l.key) ? '✅' : '▫️'} ${l.name} — ${l.amountLabel(multipliers[l.key] ?? 1)}');
      }
    });
    return b.toString();
  }
}
