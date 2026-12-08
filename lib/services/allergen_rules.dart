import '../core/text_utils.dart';
import '../models/allergy.dart';

/// Which allergens an ingredient name contains, or may hide. Rule order matters only
/// for readability; all matching rules apply. Patterns run on normalize()d text.
class _Rule {
  const _Rule(this.pattern, {this.contains = const {}, this.may = const {}, this.unless});
  final String pattern;
  final Set<Allergen> contains;
  final Set<Allergen> may;

  /// If this also matches, the rule does not apply (e.g. "coconut milk" is not dairy).
  final String? unless;
}

const _plantMilk = r'\b(coconut|almond|oat|soy|soya|rice|cashew|hemp|pea|plant|vegan|dairy free|non dairy)\s+(milk|cream|yogh?urt|cheese|butter|creamer)';
const _notButter = r'\b(peanut|nut|almond|cashew|cocoa|shea|apple|seed|sunflower)\s+butter\b|\bbutter\s*(beans?|nut|scotch|milk)\b|\bbutternut\b|dairy free spread|vegan butter';
const _gfFlour = r'\b(rice|corn|maize|cassava|chickpea|gram|besan|almond|coconut|tapioca|potato|plantain|yam|teff|sorghum|millet|buckwheat|gluten free)\s+(flour|starch|noodles?|pasta|bread|tortillas?)\b|\bcornflour\b|\bglass noodles\b|\bgluten free\b';

const List<_Rule> _rules = [
  // ---- Peanuts
  _Rule(r'\b(peanuts?|groundnuts?|monkey nuts?|arachis|kuli ?kuli|satay|yaji|suya spice|suya pepper|groundnut paste|peanut butter|maafe|mafe|nkatenkwan)\b', contains: {Allergen.peanuts}),
  _Rule(r'\bmixed nuts\b|\bnuts\b', may: {Allergen.peanuts, Allergen.treeNuts}),
  // ---- Tree nuts
  _Rule(r'\b(almonds?|cashews?|walnuts?|pecans?|pistachios?|hazelnuts?|macadamias?|brazil nuts?|pine nuts?|chestnuts?|praline|marzipan|frangipane|nutella|pesto|baklava|amaretti|almond (milk|flour|butter|extract))\b',
      contains: {Allergen.treeNuts}, unless: r'\bwater chestnuts?\b'),
  _Rule(r'\b(nougat|nut oil|nut butter|granola|muesli|trail mix)\b', may: {Allergen.treeNuts, Allergen.peanuts}),
  // ---- Dairy
  _Rule(r'\b(milk|cream|butter|ghee|cheese|cheddar|parmesan|pecorino|mozzarella|ricotta|feta|halloumi|mascarpone|gouda|brie|paneer|labneh|kefir|whey|casein|lactose|yogh?urt|curd|buttermilk|creme fraiche|sour cream|ice cream|custard|bechamel|alfredo|kaymak|ayran|lassi|queso|cotija|crema|evaporated|condensed|milk powder|skimmed|double cream|single cream|whipping cream|clotted cream|raita|tzatziki|gelato|cheesecake|milkshake|latte|cappuccino|creamy|carbonara)\b',
      contains: {Allergen.dairy}, unless: '$_plantMilk|$_notButter|\\bcream of tartar\\b|\\bcream crackers?\\b'),
  _Rule(r'\b(chocolate|caramel|toffee|fudge|pastry|croissant|brioche|pancakes?|waffles?|biscuits?|cookies?|cake|naan|mashed potato)\b', may: {Allergen.dairy}),
  // ---- Eggs
  _Rule(r'\b(eggs?|egg yolks?|egg whites?|mayonnaise|mayo|aioli|meringue|hollandaise|bearnaise|frittata|omelett?e|quiche|custard|brioche|egg noodles?|eggnog|tamagoyaki|moi moi|moin moin|scotch egg|carbonara|pavlova)\b',
      contains: {Allergen.eggs}, unless: r'\beggplants?\b|\begg free\b|\bvegan mayo'),
  _Rule(r'\b(cake|pancakes?|waffles?|cookies?|biscuits?|fresh pasta|noodles|batter|tempura|breaded|dumpling wrappers?|puff puff|chin chin|brownies?|muffins?|doughnuts?|donuts?)\b', may: {Allergen.eggs}),
  // ---- Gluten
  _Rule(r'\b(wheat|flour|bread|breadcrumbs|panko|pasta|spaghetti|macaroni|penne|fettuccine|linguine|lasagne|lasagna|tagliatelle|noodles?|ramen|udon|couscous|semolina|bulgur|barley|rye|spelt|farro|seitan|pita|pitta|naan|chapati|roti|paratha|tortillas?|wraps?|filo|phyllo|yufka|pastry|croissant|brioche|bagel|pretzel|croutons?|crackers?|biscuits?|cookies?|cake|pizza|dough|soy sauce|teriyaki|beer|malt|gyoza wrappers?|wonton|dumpling wrappers?|batter|tempura|breaded|chin chin|puff puff|pie|crumble|pancakes?|waffles?|muffins?|brownies?|doughnuts?|donuts?|cereal|bulghur|freekeh|orzo|gnocchi|roux|gravy granules)\b',
      contains: {Allergen.gluten}, unless: '$_gfFlour|\\bbreadfruit\\b|\\bbuckwheat\\b|\\btamari\\b|\\brice paper\\b|\\bcorn tortillas?\\b'),
  _Rule(r'\b(oats?|oatmeal|porridge oats|stock cubes?|bouillon|seasoning cubes?|maggi|knorr|gravy|sauce mix|hoisin|miso|worcestershire|fried|frying)\b', may: {Allergen.gluten}),
  // ---- Soy
  _Rule(r'\b(soy|soya|soybeans?|tofu|tempeh|edamame|miso|tamari|teriyaki|soy sauce|natto|yuba|textured vegetable protein|tvp|hoisin)\b', contains: {Allergen.soy}),
  _Rule(r'\b(stock cubes?|bouillon|seasoning cubes?|maggi|knorr|vegetable oil|chocolate|margarine|sauce mix|lecithin)\b', may: {Allergen.soy}),
  // ---- Fish
  _Rule(r'\b(fish|salmon|tuna|cod|haddock|tilapia|mackerel|sardines?|anchov(y|ies)|herring|trout|catfish|stockfish|saltfish|bacalao|snapper|sea bass|seabass|hake|pollock|swordfish|bonito|katsuobushi|dashi|fish sauce|worcestershire|eel|roe|caviar|panga|kipper|smoked fish|dried fish|bonga|sushi|sashimi|nigiri|fish sauce|nam pla|garum|surimi|kamaboko)\b',
      contains: {Allergen.fish}, unless: r'\bcrayfish\b|\bshellfish\b|\bfish free\b'),
  _Rule(r'\b(caesar|stock cubes?|seasoning cubes?|bouillon|curry paste|kimchi)\b', may: {Allergen.fish}),
  // ---- Shellfish (crustaceans + molluscs)
  _Rule(r'\b(shrimps?|prawns?|crayfish|crawfish|crabs?|lobsters?|langoustines?|scampi|scallops?|mussels?|clams?|oysters?|squid|calamari|octopus|cuttlefish|periwinkles?|whelks?|cockles?|snails?|escargot|shrimp paste|oyster sauce|shellfish|seafood|ground crayfish|dried shrimp|bagoong|belacan|kapi)\b',
      contains: {Allergen.shellfish}),
  _Rule(r'\b(fish sauce|curry paste|xo sauce|stock cubes?|seasoning cubes?|bouillon)\b', may: {Allergen.shellfish}),
  // ---- Sesame
  _Rule(r'\b(sesame|tahini|tahina|benne|gomasio|halva|halwa|hummus|houmous|sesame oil|sesame seeds|furikake|zaatar|za atar|simit|gomashio)\b', contains: {Allergen.sesame}),
  _Rule(r'\b(bread|burger buns?|bagel|hoisin|dressing|spice mix|crackers?)\b', may: {Allergen.sesame}),
  // ---- Mustard
  _Rule(r'\b(mustard|dijon|mustard seeds?|mustard oil|wholegrain mustard|kasundi)\b', contains: {Allergen.mustard}),
  _Rule(r'\b(curry powder|curry paste|mayonnaise|mayo|dressing|vinaigrette|piccalilli|spice mix|seasoning|ketchup|relish|pickle)\b', may: {Allergen.mustard}),
  // ---- Celery
  _Rule(r'\b(celery|celeriac|celery salt|celery seeds?)\b', contains: {Allergen.celery}),
  _Rule(r'\b(stock|stock cubes?|bouillon|seasoning cubes?|soup|gravy|curry powder|spice mix|mirepoix|soffritto|sofrito)\b', may: {Allergen.celery}),
  // ---- Lupin
  _Rule(r'\b(lupin|lupine|lupini)\b', contains: {Allergen.lupin}),
  // ---- Sulphites
  _Rule(r'\b(wine|sulphites?|sulfites?|dried apricots?|sherry|port|vermouth|cider)\b', contains: {Allergen.sulphites}, unless: r'\bwine vinegar\b'),
  _Rule(r'\b(vinegar|dried fruit|raisins?|sultanas?|dates|prunes|pickles?|grape juice|cordial|squash drink|sausages?)\b', may: {Allergen.sulphites}),
  // ---- Dressings / sauces that commonly hide several allergens
  _Rule(r'\b(dressing|vinaigrette|salad dressing|ranch)\b', may: {Allergen.eggs, Allergen.dairy, Allergen.treeNuts, Allergen.peanuts}),
];

final _compiled = [
  for (final r in _rules)
    (RegExp(r.pattern), r.unless == null ? null : RegExp(r.unless!), r.contains, r.may),
];

/// (contains, mayContain) for an ingredient name (+ optional note).
(Set<Allergen>, Set<Allergen>) allergensOf(String name, {String note = ''}) {
  // "Salt (for the pasta water)" is salt: drop usage notes in brackets before matching.
  final clean = name.replaceAll(RegExp(r'\((?:for|to|from|used|optional|about|in|as)\b[^)]*\)', caseSensitive: false), ' ');
  final n = normalize('$clean ${note.isEmpty ? '' : note}').replaceAll('-', ' ');
  final contains = <Allergen>{};
  final may = <Allergen>{};
  for (final (re, unless, c, m) in _compiled) {
    if (!re.hasMatch(n)) continue;
    if (unless != null && unless.hasMatch(n)) {
      // The exception only covers its own words: re-test without them.
      final stripped = n.replaceAll(unless, ' ');
      if (!re.hasMatch(stripped)) continue;
    }
    contains.addAll(c);
    may.addAll(m);
  }
  may.removeAll(contains);
  return (contains, may);
}

/// Safe swaps per allergen (and per ingredient where we know a better match).
const kSwapByIngredient = <String, Map<Allergen, String>>{
  'cream': {Allergen.dairy: 'swap_oat_cream'},
  'butter': {Allergen.dairy: 'swap_olive_oil'},
  'cheese': {Allergen.dairy: 'swap_nutritional_yeast'},
  'parmesan': {Allergen.dairy: 'swap_nutritional_yeast'},
  'milk': {Allergen.dairy: 'swap_oat_milk'},
  'yogurt': {Allergen.dairy: 'swap_coconut_yogurt'},
  'yoghurt': {Allergen.dairy: 'swap_coconut_yogurt'},
  'pasta': {Allergen.gluten: 'swap_gf_pasta'},
  'spaghetti': {Allergen.gluten: 'swap_gf_pasta'},
  'noodles': {Allergen.gluten: 'swap_rice_noodles'},
  'flour': {Allergen.gluten: 'swap_gf_flour'},
  'bread': {Allergen.gluten: 'swap_gf_bread'},
  'couscous': {Allergen.gluten: 'swap_quinoa'},
  'soy sauce': {Allergen.gluten: 'swap_tamari', Allergen.soy: 'swap_coconut_aminos'},
  'stock cube': {Allergen.gluten: 'swap_homemade_stock', Allergen.soy: 'swap_homemade_stock', Allergen.celery: 'swap_homemade_stock'},
  'peanut': {Allergen.peanuts: 'swap_sunflower_butter'},
  'groundnut': {Allergen.peanuts: 'swap_sunflower_butter'},
  'egg': {Allergen.eggs: 'swap_flax_egg'},
  'mayonnaise': {Allergen.eggs: 'swap_vegan_mayo'},
  'fish': {Allergen.fish: 'swap_tofu_or_chicken'},
  'salmon': {Allergen.fish: 'swap_tofu_or_chicken'},
  'tuna': {Allergen.fish: 'swap_tofu_or_chicken'},
  'fish sauce': {Allergen.fish: 'swap_lime_salt'},
  'shrimp': {Allergen.shellfish: 'swap_chicken_mushroom'},
  'prawn': {Allergen.shellfish: 'swap_chicken_mushroom'},
  'crayfish': {Allergen.shellfish: 'swap_smoked_paprika'},
  'sesame': {Allergen.sesame: 'swap_sunflower_seeds'},
  'tahini': {Allergen.sesame: 'swap_sunflower_butter'},
  'mustard': {Allergen.mustard: 'swap_lemon_vinegar'},
  'dressing': {Allergen.mustard: 'swap_olive_oil_lemon', Allergen.eggs: 'swap_olive_oil_lemon', Allergen.treeNuts: 'swap_olive_oil_lemon', Allergen.peanuts: 'swap_olive_oil_lemon', Allergen.dairy: 'swap_olive_oil_lemon'},
  'wine': {Allergen.sulphites: 'swap_stock_lemon'},
};

const kSwapByAllergen = <Allergen, String>{
  Allergen.peanuts: 'swap_sunflower_butter',
  Allergen.treeNuts: 'swap_seeds',
  Allergen.dairy: 'swap_oat_cream',
  Allergen.eggs: 'swap_flax_egg',
  Allergen.gluten: 'swap_gf_flour',
  Allergen.soy: 'swap_coconut_aminos',
  Allergen.fish: 'swap_tofu_or_chicken',
  Allergen.shellfish: 'swap_chicken_mushroom',
  Allergen.sesame: 'swap_sunflower_seeds',
  Allergen.mustard: 'swap_lemon_vinegar',
  Allergen.celery: 'swap_fennel',
  Allergen.lupin: 'swap_chickpea_flour',
  Allergen.sulphites: 'swap_stock_lemon',
};

String swapFor(String ingredient, Allergen a) {
  final n = normalize(ingredient);
  for (final e in kSwapByIngredient.entries) {
    if (n.contains(e.key) && e.value.containsKey(a)) return e.value[a]!;
  }
  return kSwapByAllergen[a]!;
}
