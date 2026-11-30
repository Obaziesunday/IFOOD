import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models/recipe.dart';
import '../state/allergy_provider.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/settings_provider.dart';
import '../state/taste_provider.dart';
import 'match.dart';

/// Personal picks with a Match % (tastes + fridge/pantry), never containing the cook's
/// saved allergens. Candidates: dishes of the cook's favourite countries + every Signature.
Future<List<(Recipe, int)>> personalPicks(BuildContext context, {int count = 10, bool mainsOnly = false, int perCountry = 2}) async {
  final content = context.read<ContentProvider>();
  final taste = context.read<TasteProvider>();
  final lib = context.read<LibraryProvider>();
  final allergies = context.read<AllergyProvider>().profile;
  final s = context.read<SettingsProvider>();
  final have = {...lib.fridge, ...lib.myPantry.map((k) => k.startsWith('name:') ? k.substring(5) : k.split('-').skip(1).join(' '))};

  final countries = taste.orderCountries(content.countries.map((c) => c.id).toList());
  final ids = <String>{if (s.countryId != null) s.countryId!, ...countries.take(4)};
  final pool = <String, Recipe>{};
  for (final id in ids) {
    for (final r in await content.countryDishes(id)) {
      pool[r.id] = r;
    }
  }
  final sigIds = [for (final c in content.countries) ?c.signatureDishId];
  for (final r in await content.recipes(sigIds.take(40).toList())) {
    pool[r.id] = r;
  }
  const notMains = {'dessert', 'side', 'bread', 'snack', 'salad', 'drink'};
  final scored = <(Recipe, int)>[];
  for (final r in pool.values) {
    if (r.isDrink || r.steps.isEmpty) continue;
    if (mainsOnly && notMains.contains(r.category)) continue;
    final m = matchPercent(r, taste, have: have, allergies: allergies);
    if (m != null) scored.add((r, m));
  }
  scored.sort((a, b) {
    final c = b.$2.compareTo(a.$2);
    return c != 0 ? c : (b.$1.isSignature ? 1 : 0).compareTo(a.$1.isSignature ? 1 : 0);
  });
  final out = <(Recipe, int)>[];
  final perC = <String, int>{};
  for (final e in scored) {
    if ((perC[e.$1.countryId] ?? 0) >= perCountry) continue;
    perC[e.$1.countryId] = (perC[e.$1.countryId] ?? 0) + 1;
    out.add(e);
    if (out.length >= count) break;
  }
  return out;
}

/// "Vegetarian", "Quick", "Spicy"… — one honest label for a card.
String? dishLabelKey(Recipe r) {
  if (r.tags.contains('vegan')) return 'label_vegan';
  if (r.isVegetarian) return 'label_vegetarian';
  if (r.nutrition.protein >= 25) return 'label_high_protein';
  if (r.isSweet) return 'label_sweet';
  if (r.isSpicy) return 'label_spicy';
  if (r.isQuick) return 'label_quick';
  if (r.tags.contains('comfort')) return 'label_comfort';
  return null;
}

/// "Simmer sauce" — a short name for a step.
String shortStep(RecipeStep s) {
  final src = s.chefInstruction.isNotEmpty ? s.chefInstruction : s.instruction;
  final first = src.split(RegExp(r'[.,;:—–(]')).first.trim();
  final words = first.split(RegExp(r'\s+'));
  return words.length <= 4 ? first : '${words.take(4).join(' ')}…';
}
