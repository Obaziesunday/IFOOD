import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '../core/text_utils.dart';
import '../data/ingredient_catalog.dart';
import '../models/family_recipe.dart';
import 'firebase_bootstrap.dart';

/// A dish the parser can recognise in what Mum says ("this is my egusi soup").
class KnownDish {
  const KnownDish(this.title, this.countryId, [this.aliases = const []]);
  final String title;
  final String countryId;
  final List<String> aliases;
}

/// Grandma Mode: voice → structured recipe.
///
/// Pipeline: speech-to-text → LLM structuring → [StructuredRecipe] JSON
/// {title, countryId, ingredients[{name, amount, unit, isEstimated, originalPhrase}],
///  steps[{order, instruction, timerSec, tip}], story}.
///
/// When the Firebase `grandma` Cloud Function is deployed (functions/src/index.ts) the
/// transcript (or uploaded audio) is structured by Claude in the cloud. Otherwise the
/// on-device parser below does a realistic first draft that the family then approves.
class GrandmaService {
  const GrandmaService();

  /// [transcript] from live speech-to-text / the guided interview. For an uploaded voice
  /// note, pass [audioStoragePath] (Firebase Storage) — transcribed in the cloud.
  Future<StructuredRecipe> processVoiceToRecipe({
    required String transcript,
    String language = 'en',
    String? audioStoragePath,
    String? titleHint,
    List<KnownDish> dishes = const [],
  }) async {
    if (FirebaseBootstrap.ready) {
      try {
        final res = await FirebaseFunctions.instance
            .httpsCallable('grandma', options: HttpsCallableOptions(timeout: const Duration(seconds: 60)))
            .call<Map<String, dynamic>>({
          'transcript': transcript,
          'language': language,
          'audioPath': ?audioStoragePath,
          'titleHint': ?titleHint,
        });
        final r = StructuredRecipe.fromJson(res.data);
        if (!r.isEmpty) return _ensureAmounts(r);
      } catch (e) {
        debugPrint('grandma function unavailable, using on-device parser: $e');
      }
    }
    // TODO(cloud): uploaded audio needs the `grandma` function (Speech-to-Text) to be transcribed.
    return parseTranscript(transcript, titleHint: titleHint, dishes: dishes);
  }

  // ---------------------------------------------------------------- on-device parser

  static const _numberWords = {
    'a': 1.0, 'an': 1.0, 'one': 1.0, 'two': 2.0, 'three': 3.0, 'four': 4.0, 'five': 5.0, 'six': 6.0, 'seven': 7.0,
    'eight': 8.0, 'nine': 9.0, 'ten': 10.0, 'eleven': 11.0, 'twelve': 12.0, 'fifteen': 15.0, 'twenty': 20.0,
    'thirty': 30.0, 'forty': 40.0, 'forty-five': 45.0, 'fifty': 50.0, 'sixty': 60.0, 'half': 0.5, 'quarter': 0.25,
    'couple': 2.0, 'few': 3.0, 'several': 4.0,
  };

  static const _units = {
    'cooking spoon': 'cooking spoon', 'cooking spoons': 'cooking spoon', 'serving spoon': 'cooking spoon',
    'tablespoon': 'tbsp', 'tablespoons': 'tbsp', 'tbsp': 'tbsp', 'spoon': 'tbsp', 'spoons': 'tbsp',
    'teaspoon': 'tsp', 'teaspoons': 'tsp', 'tsp': 'tsp', 'cup': 'cup', 'cups': 'cup', 'derica': 'derica', 'dericas': 'derica',
    'paint': 'paint bucket', 'mudu': 'mudu', 'handful': 'handful', 'handfuls': 'handful', 'pinch': 'pinch', 'pinches': 'pinch',
    'kg': 'kg', 'kilo': 'kg', 'kilos': 'kg', 'kilogram': 'kg', 'kilograms': 'kg', 'g': 'g', 'grams': 'g', 'gram': 'g',
    'litre': 'l', 'litres': 'l', 'liter': 'l', 'liters': 'l', 'ml': 'ml', 'tin': 'tin', 'tins': 'tin', 'can': 'tin',
    'cans': 'tin', 'cube': 'cube', 'cubes': 'cube', 'piece': 'piece', 'pieces': 'piece', 'wrap': 'wrap', 'wraps': 'wrap',
    'bulb': 'bulb', 'bulbs': 'bulb', 'clove': 'clove', 'cloves': 'clove', 'bunch': 'bunch', 'bunches': 'bunch',
    'sachet': 'sachet', 'sachets': 'sachet', 'bottle': 'bottle', 'bottles': 'bottle', 'packet': 'packet', 'packets': 'packet',
    'pound': 'lb', 'pounds': 'lb', 'lb': 'lb', 'mug': 'cup', 'mugs': 'cup', 'bowl': 'bowl', 'bowls': 'bowl',
  };

  /// Vague phrases → an estimate. Order matters (longest first).
  static const _vague = <String, (double, String?)>{
    'small-small': (1, 'cooking spoon'),
    'small small': (1, 'cooking spoon'),
    'small amount': (1, 'tbsp'),
    'a little bit': (1, 'tsp'),
    'little bit': (1, 'tsp'),
    'a little': (1, 'tsp'),
    'a bit of': (1, 'tsp'),
    'a touch of': (0.5, 'tsp'),
    'a dash of': (0.5, 'tsp'),
    'a pinch': (1, 'pinch'),
    'to taste': (1, 'pinch'),
    'as you like': (1, 'tsp'),
    'enough': (2, 'cooking spoon'),
    'plenty': (3, 'cooking spoon'),
    'plenty plenty': (4, 'cooking spoon'),
    'a lot of': (3, 'cooking spoon'),
    'lots of': (3, 'cooking spoon'),
    'some': (2, 'tbsp'),
    'small': (1, 'tbsp'),
    'big': (2, 'cooking spoon'),
    'handful': (1, 'handful'),
    'one handful': (1, 'handful'),
  };

  /// Extra vocabulary beyond the 200-item catalogue (Nigerian / Caribbean / South Asian pantry words).
  static const _extraIngredients = [
    'pepper', 'ata rodo', 'tatashe', 'iru', 'ogiri', 'uda', 'uziza', 'ugu', 'efo', 'ewedu', 'utazi', 'scent leaf',
    'stock fish', 'ponmo', 'shaki', 'kpomo', 'periwinkle', 'snail', 'cow foot', 'oxtail', 'maggi', 'knorr',
    'seasoning', 'bouillon', 'water', 'oil', 'beans', 'meat', 'locust bean', 'dry fish', 'catfish', 'pepper mix',
    'all purpose seasoning', 'jerk seasoning', 'pimento', 'callaloo', 'ackee', 'saltfish', 'dumplings', 'masa',
  ];

  /// Default estimates when Mum names an ingredient without any amount.
  static (double, String) _defaultFor(String name) {
    final n = normalize(name);
    bool any(List<String> w) => w.any(n.contains);
    if (any(['salt', 'pepper', 'spice', 'powder', 'seasoning', 'thyme', 'curry', 'cumin', 'nutmeg', 'cinnamon', 'paprika', 'herb', 'leaves', 'leaf'])) {
      return (1, 'tsp');
    }
    if (any(['maggi', 'knorr', 'cube', 'bouillon'])) return (2, 'cube');
    if (any(['oil', 'butter', 'ghee'])) return (2, 'cooking spoon');
    if (any(['water', 'stock', 'broth', 'milk'])) return (2, 'cup');
    if (any(['crayfish', 'locust', 'iru'])) return (2, 'tbsp');
    if (any(['chicken', 'beef', 'goat', 'meat', 'fish', 'lamb', 'pork', 'turkey', 'prawn', 'shrimp', 'stockfish', 'snail', 'ponmo'])) {
      return (500, 'g');
    }
    if (any(['rice', 'beans', 'flour', 'garri', 'semolina', 'pasta', 'spaghetti', 'egusi', 'ogbono', 'lentil'])) return (2, 'cup');
    if (any(['crayfish', 'locust', 'iru'])) return (2, 'tbsp');
    if (any(['scotch bonnet', 'chilli', 'ata rodo', 'habanero'])) return (2, 'piece');
    if (any(['onion', 'tomato', 'bell pepper', 'tatashe', 'plantain', 'egg', 'potato', 'yam', 'carrot'])) return (2, 'piece');
    if (any(['garlic'])) return (3, 'clove');
    if (any(['paste', 'puree'])) return (2, 'tbsp');
    return (1, 'piece');
  }

  static final _vocab = () {
    final words = <String>{
      for (final x in kAllCatalogIngredients) normalize(x),
      for (final x in _extraIngredients) normalize(x),
    }..removeWhere((w) => w.isEmpty);
    // Longest first so "palm oil" wins over "oil", "scotch bonnet" over "pepper".
    return words.toList()..sort((a, b) => b.length.compareTo(a.length));
  }();

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  static double? _num(String w) {
    final d = double.tryParse(w);
    if (d != null) return d;
    final f = RegExp(r'^(\d+)/(\d+)$').firstMatch(w);
    if (f != null) return int.parse(f.group(1)!) / int.parse(f.group(2)!);
    return _numberWords[w];
  }

  /// Seconds mentioned in a sentence: "for 20 minutes", "about ten mins", "half an hour", "1 hour".
  static int timerIn(String sentence) {
    final s = sentence.toLowerCase().replaceAll('-', ' ');
    if (RegExp(r'half (an )?hour').hasMatch(s)) return 1800;
    final m = RegExp(r'(\d+(?:\.\d+)?|[a-z]+)(?: to (\d+|[a-z]+))?\s*(minutes?|mins?|hours?|hrs?|seconds?|secs?)\b').firstMatch(s);
    if (m == null) return 0;
    var n = _num(m.group(2) ?? m.group(1)!) ?? _num(m.group(1)!);
    if (n == null) return 0;
    final unit = m.group(3)!;
    final mult = unit.startsWith('h') ? 3600 : (unit.startsWith('s') ? 1 : 60);
    return (n * mult).round();
  }

  static final _tipRe = RegExp(r"\b(don'?t|do not|never|make sure|be careful|careful|always|the secret|secret is|trick|so that|so it|otherwise)\b", caseSensitive: false);
  static final _storyRe = RegExp(r"\b(my mother|my mum|my mom|my grandmother|grandma|my father|when i was|we used to|back home|in the village|christmas|sunday|every sunday|growing up|my family|years ago|taught me|wedding|festival)\b", caseSensitive: false);
  static final _splitRe = RegExp(r"(?<=[.!?])\s+|\b(?:and then|then|after that|afterwards|next|after which|once that is done|when it is done)\b[,]?\s*", caseSensitive: false);

  /// Turns free speech into a draft recipe. Never leaves an amount blank; never throws.
  static StructuredRecipe parseTranscript(String transcript, {String? titleHint, List<KnownDish> dishes = const []}) {
    final text = transcript.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) {
      return StructuredRecipe(title: titleHint?.trim() ?? '', countryId: '', ingredients: const [], steps: const []);
    }
    final low = text.toLowerCase();

    // ---- title & country
    var title = (titleHint ?? '').trim();
    var countryId = '';
    KnownDish? best;
    for (final d in dishes) {
      for (final n in [d.title, ...d.aliases]) {
        final k = normalize(n);
        if (k.length >= 4 && ' ${normalize(low)} '.contains(' $k ') && (best == null || k.length > normalize(best.title).length)) best = d;
      }
    }
    if (title.isNotEmpty) {
      final hint = normalize(title);
      for (final d in dishes) {
        if (normalize(d.title) == hint || d.aliases.any((a) => normalize(a) == hint)) best = d;
      }
    }
    if (best != null) {
      countryId = best.countryId;
      if (title.isEmpty) title = best.title;
    }
    if (title.isEmpty) {
      final m = RegExp(r"(?:this is (?:how (?:i|we) (?:make|cook)|my|our)|recipe for|how to (?:make|cook)|i'?m making|we are making|today we (?:make|cook))\s+(?:my |our |the |a )?([a-z' -]{3,40}?)(?:[.,!]| and | with | for |$)",
              caseSensitive: false)
          .firstMatch(text);
      if (m != null) title = titleCase(m.group(1)!.trim());
    }

    // ---- sentences → steps / tips / story
    final parts = text.split(_splitRe).map((s) => s.trim()).where((s) => s.length > 2).toList();
    final steps = <FamilyStep>[];
    final story = <String>[];
    for (final p in parts) {
      if (_storyRe.hasMatch(p) && !RegExp(r'\b(add|put|pour|stir|cook|fry|boil|wash|cut|blend)\b', caseSensitive: false).hasMatch(p)) {
        story.add(_cap(p));
        continue;
      }
      final isTip = _tipRe.hasMatch(p) && steps.isNotEmpty && !RegExp(r'^(add|put|pour|stir|fry|boil|wash|cut|blend|mix)\b', caseSensitive: false).hasMatch(p);
      if (isTip) {
        final last = steps.removeLast();
        steps.add(last.copyWith(tip: [last.tip, _cap(p)].where((x) => x.isNotEmpty).join(' ')));
        continue;
      }
      final clean = p.replaceAll(RegExp(r'[.!?]+$'), '');
      if (RegExp(r"^(this is|today|okay|ok|so|um|er|hello|hi)\b[^.]{0,40}$", caseSensitive: false).hasMatch(clean) && timerIn(p) == 0) continue;
      // "Stir it well, don't let it burn" → instruction + tip.
      final tipAt = RegExp(r",\s*(?=(don'?t|do not|never|make sure|be careful|careful|so that|otherwise)\b)", caseSensitive: false).firstMatch(clean);
      final instruction = tipAt == null ? clean : clean.substring(0, tipAt.start);
      final tip = tipAt == null ? '' : _cap(clean.substring(tipAt.end));
      steps.add(FamilyStep(order: steps.length + 1, instruction: _cap(instruction), timerSec: timerIn(p), tip: tip));
    }

    // ---- ingredients with amounts
    final ingredients = <String, FamilyIngredient>{};
    final norm = ' ${normalize(low.replaceAll('-', ' '))} ';
    for (final v in _vocab) {
      // Skip words already covered by a longer ingredient ("oil" inside "palm oil").
      if (ingredients.keys.any((k) => ' $k '.contains(' $v '))) continue;
      final hits = [
        ...RegExp('(?<= )${RegExp.escape(v)}(?:e?s)?(?= )').allMatches(norm).map((m) => m.start),
      ];
      if (hits.isEmpty) continue;
      FamilyIngredient? found;
      for (final idx in hits) {
        final f = _amountBefore(norm.substring(0, idx).trim(), v);
        if (f == null) continue;
        if (found == null || (found.isEstimated && !f.isEstimated)) found = f;
        if (!found.isEstimated) break;
      }
      if (found == null) {
        final (a, u) = _defaultFor(v);
        found = FamilyIngredient(name: _cap(v), amount: a, unit: u, isEstimated: true, originalPhrase: v);
      }
      ingredients[v] = found;
    }
    // Keep the order Mum mentioned them in.
    final ordered = ingredients.values.toList()
      ..sort((a, b) => norm.indexOf(' ${normalize(a.name)}').compareTo(norm.indexOf(' ${normalize(b.name)}')));

    return _ensureAmounts(StructuredRecipe(
      title: title.isEmpty ? '' : title,
      countryId: countryId,
      ingredients: ordered,
      steps: [for (final (i, s) in steps.indexed) s.copyWith(order: i + 1)],
      story: story.join(' '),
    ));
  }

  /// Amount said right before an ingredient mention, or null if none.
  static FamilyIngredient? _amountBefore(String before, String v) {
    final words = before.split(' ');
    final w = words.length > 6 ? words.sublist(words.length - 6) : words;
    final tail = w.join(' ');
    final name = _cap(v);
    // Numbers + units: "2 cups of", "three", "1 cooking spoon".
    var i = w.length - 1;
    while (i >= 0 && const {'of', 'the', 'fresh', 'big', 'small', 'large', 'medium', 'dry', 'dried'}.contains(w[i])) {
      i--;
    }
    if (i >= 0) {
      String? unit;
      var j = i;
      if (j > 0 && _units.containsKey('${w[j - 1]} ${w[j]}')) {
        unit = _units['${w[j - 1]} ${w[j]}'];
        j -= 2;
      } else if (_units.containsKey(w[j])) {
        unit = _units[w[j]];
        j -= 1;
      }
      final n = j >= 0 ? _num(w[j]) : null;
      if (n != null && !(w[j] == 'a' && unit == null) && !(w[j] == 'an' && unit == null)) {
        return FamilyIngredient(name: name, amount: n, unit: unit ?? 'piece', originalPhrase: '${w.sublist(j).join(' ')} $v'.trim());
      }
    }
    // Vague phrases: "small small palm oil", "a little salt", "plenty pepper", "salt to taste".
    for (final e in _vague.entries) {
      final k = normalize(e.key.replaceAll('-', ' '));
      if (tail.endsWith(' $k') || tail == k || tail.endsWith(' $k of') || tail.endsWith(' $k of the')) {
        return FamilyIngredient(name: name, amount: e.value.$1, unit: e.value.$2 ?? 'tbsp', isEstimated: true, originalPhrase: '${e.key} $v');
      }
    }
    return null;
  }

  /// Safety net for any source (cloud or local): no blank amounts, ever.
  static StructuredRecipe _ensureAmounts(StructuredRecipe r) => StructuredRecipe(
        title: r.title,
        countryId: r.countryId,
        story: r.story,
        steps: r.steps,
        ingredients: [
          for (final i in r.ingredients)
            if (i.amount > 0 && i.unit.isNotEmpty)
              i
            else
              () {
                final (a, u) = _defaultFor(i.name);
                return i.copyWith(amount: a, unit: u, isEstimated: true, originalPhrase: i.originalPhrase.isEmpty ? i.name : i.originalPhrase);
              }(),
        ],
      );
}
