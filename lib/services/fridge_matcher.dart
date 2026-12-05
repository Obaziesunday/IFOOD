import '../core/text_utils.dart';
import '../models/pantry.dart';
import '../models/recipe.dart';
import 'shopping_service.dart' show estimateCost;

/// Always assumed to be in the kitchen; never counted as missing.
const kStaples = {'salt', 'water', 'black pepper', 'pepper', 'vegetable oil', 'cooking oil', 'sunflower oil', 'rapeseed oil', 'oil', 'ice', 'sugar'};

/// Words that change what an ingredient is ("chicken" ≠ "chicken stock").
const _distinct = {'paste', 'powder', 'sauce', 'stock', 'juice', 'oil', 'flour', 'milk', 'cream', 'cube', 'cubes', 'vinegar', 'leaf', 'leaves', 'seed', 'seeds', 'extract', 'butter', 'syrup', 'wine', 'water'};
const _noise = {'fresh', 'large', 'small', 'medium', 'chopped', 'sliced', 'diced', 'minced', 'grated', 'peeled', 'boneless', 'skinless', 'ripe', 'dried', 'whole', 'finely', 'roughly', 'thinly', 'raw', 'cooked', 'optional', 'plus', 'extra', 'for', 'to', 'of', 'and', 'or', 'a', 'the', 'serve', 'serving', 'garnish', 'bone', 'in', 'thighs', 'thigh', 'breast', 'breasts', 'fillet', 'fillets', 'drumsticks', 'pieces', 'cut', 'into', 'chunks', 'cloves', 'clove', 'bunch'};

String _sing(String w) {
  if (w.length > 4 && w.endsWith('oes')) return w.substring(0, w.length - 2);
  if (w.length > 4 && w.endsWith('ies')) return '${w.substring(0, w.length - 3)}y';
  if (w.length > 3 && w.endsWith('s') && !w.endsWith('ss')) return w.substring(0, w.length - 1);
  return w;
}

Set<String> ingredientWords(String name) {
  final base = normalize(name.split(RegExp(r'[(,]')).first);
  return base.split(' ').where((w) => w.isNotEmpty && !_noise.contains(w)).map(_sing).toSet();
}

bool isStaple(Ingredient i) {
  final n = normalize(i.name.split(RegExp(r'[(,]')).first);
  return kStaples.contains(n) || n == 'salt and pepper' || n.endsWith(' salt') && n.split(' ').length <= 2;
}

/// Does "have" (what the user ticked) cover this ingredient name?
bool covers(String have, String ingredientName) {
  final h = ingredientWords(have);
  final w = ingredientWords(ingredientName);
  if (h.isEmpty || w.isEmpty) return false;
  if (!h.every(w.contains)) return false;
  final extra = w.difference(h);
  return !extra.any(_distinct.contains);
}

class MissingItem {
  const MissingItem(this.ingredient, this.swap);
  final Ingredient ingredient;
  final PantrySwap? swap;
}

class FridgeMatch {
  const FridgeMatch({
    required this.recipe,
    required this.percent,
    required this.matched,
    required this.total,
    required this.missing,
    required this.viaSwap,
    required this.savedCost,
  });
  final Recipe recipe;
  final int percent;
  final int matched;
  final int total;
  final List<MissingItem> missing;

  /// "Using your spinach instead of Ugu leaf".
  final List<(String have, String instead)> viaSwap;

  /// Static cost of the ingredients you already have (location currency).
  final double savedCost;

  bool get noShopping => missing.isEmpty;
}

/// Fridge To Feast: recipes you can make from what you have.
class FridgeMatcher {
  static const threshold = 70;

  /// [pantryFor] resolves pantry items (for swap matching) — only called for near matches.
  static Future<List<FridgeMatch>> match({
    required Iterable<Recipe> recipes,
    required Set<String> have,
    required String location,
    required Future<Map<String, PantryItem>> Function(Recipe) pantryFor,
    int minPercent = threshold,
  }) async {
    final haves = have.map((h) => h.trim()).where((h) => h.isNotEmpty).toList();
    final out = <FridgeMatch>[];
    if (haves.isEmpty) return out;
    for (final r in recipes) {
      final needed = r.ingredients.where((i) => !i.optional && !isStaple(i)).toList();
      if (needed.length < 2) continue;
      final hit = <Ingredient>[];
      final miss = <Ingredient>[];
      for (final i in needed) {
        (haves.any((h) => covers(h, i.name)) ? hit : miss).add(i);
      }
      if (hit.length / needed.length < (minPercent < 45 ? minPercent / 100 : 0.45)) continue;
      final viaSwap = <(String, String)>[];
      final missing = <MissingItem>[];
      Map<String, PantryItem>? pantry;
      for (final i in miss) {
        PantrySwap? swap;
        if (i.pantryId != null) {
          pantry ??= await pantryFor(r);
          final p = pantry[i.pantryId];
          swap = p?.swapFor(location);
          if (swap != null && !swap.isOriginal) {
            final s = swap.swapName;
            final h = haves.where((h) => covers(h, s)).firstOrNull;
            if (h != null) {
              viaSwap.add((h, i.name));
              hit.add(i);
              continue;
            }
          }
          if (swap != null && swap.isOriginal) swap = null;
        }
        missing.add(MissingItem(i, swap));
      }
      final pct = (hit.length * 100 / needed.length).round();
      if (pct < minPercent) continue;
      final saved = hit.fold<double>(0, (a, i) => a + estimateCost(i, location));
      out.add(FridgeMatch(
        recipe: r,
        percent: pct,
        matched: hit.length,
        total: needed.length,
        missing: missing,
        viaSwap: viaSwap,
        savedCost: saved,
      ));
    }
    out.sort((a, b) {
      final c = b.percent.compareTo(a.percent);
      if (c != 0) return c;
      final m = a.missing.length.compareTo(b.missing.length);
      if (m != 0) return m;
      return (b.recipe.isSignature ? 1 : 0).compareTo(a.recipe.isSignature ? 1 : 0);
    });
    return out;
  }
}

/// Ingredient chips for the Fridge picker, grouped.
const kFridgeGroups = <String, List<String>>{
  'fridge_group_produce': ['Onion', 'Tomato', 'Garlic', 'Ginger', 'Potato', 'Carrot', 'Bell pepper', 'Chilli', 'Scotch bonnet', 'Spinach', 'Cabbage', 'Plantain', 'Lemon', 'Lime', 'Avocado', 'Cucumber', 'Mushroom', 'Sweetcorn', 'Green beans', 'Aubergine', 'Okra', 'Spring onion', 'Coriander', 'Parsley', 'Mint', 'Sweet potato'],
  'fridge_group_protein': ['Chicken', 'Beef', 'Lamb', 'Goat meat', 'Pork', 'Fish', 'Prawns', 'Eggs', 'Tofu', 'Black-eyed beans', 'Kidney beans', 'Lentils', 'Chickpeas', 'Paneer', 'Bacon', 'Sausages', 'Minced beef'],
  'fridge_group_carbs': ['Rice', 'Basmati rice', 'Pasta', 'Spaghetti', 'Bread', 'Flour', 'Noodles', 'Couscous', 'Oats', 'Yam', 'Cassava', 'Garri', 'Semolina', 'Tortillas'],
  'fridge_group_tins': ['Tomato paste', 'Chopped tomatoes', 'Coconut milk', 'Stock cube', 'Chicken stock', 'Soy sauce', 'Peanut butter', 'Honey', 'Palm oil', 'Olive oil'],
  'fridge_group_dairy': ['Milk', 'Butter', 'Cheese', 'Yogurt', 'Double cream', 'Parmesan', 'Mozzarella'],
  'fridge_group_spices': ['Curry powder', 'Cumin', 'Paprika', 'Thyme', 'Chilli powder', 'Garam masala', 'Turmeric', 'Cinnamon', 'Bay leaves', 'Oregano'],
};
