import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '../core/text_utils.dart';
import '../core/units.dart';
import '../data/content_repository.dart';
import '../models/filters.dart';
import '../models/recipe.dart';
import 'firebase_bootstrap.dart';
import 'fridge_matcher.dart';

/// What an answer can offer besides text.
enum AssistantAction { rescue, fridge, budget, pantry, planner, search, chef }

class AssistantReply {
  const AssistantReply({this.text = '', this.textKey, this.args = const {}, this.lines = const [], this.recipes = const [], this.actions = const [], this.fromCloud = false});

  /// Free text (cloud) — or a localisation key + args (on-device answers).
  final String text;
  final String? textKey;
  final Map<String, Object?> args;

  /// Extra lines given as localisation keys (e.g. the 3 rescue steps).
  final List<String> lines;
  final List<Recipe> recipes;
  final List<AssistantAction> actions;
  final bool fromCloud;
}

class ChatTurn {
  const ChatTurn.user(this.userText) : reply = null;
  const ChatTurn.ifee(this.reply) : userText = null;
  final String? userText;
  final AssistantReply? reply;

  /// Saved chat history (recipes are stored by id).
  Map<String, dynamic> toJson() => userText != null
      ? {'u': userText}
      : {
          'text': reply!.text,
          'key': reply!.textKey,
          'args': reply!.args.map((k, v) => MapEntry(k, v is num ? v : '$v')),
          'lines': reply!.lines,
          'recipes': [for (final r in reply!.recipes) r.id],
          'actions': [for (final a in reply!.actions) a.name],
          'cloud': reply!.fromCloud,
        };

  static Future<ChatTurn> fromJson(Map<String, dynamic> j, Future<List<Recipe>> Function(List<String>) recipes) async {
    if (j['u'] != null) return ChatTurn.user('${j['u']}');
    return ChatTurn.ifee(AssistantReply(
      text: '${j['text'] ?? ''}',
      textKey: j['key'] as String?,
      args: Map<String, Object?>.from(j['args'] as Map? ?? const {}),
      lines: [for (final l in (j['lines'] as List? ?? const [])) '$l'],
      recipes: await recipes([for (final id in (j['recipes'] as List? ?? const [])) '$id']),
      actions: [
        for (final a in (j['actions'] as List? ?? const []))
          ...AssistantAction.values.where((x) => x.name == a),
      ],
      fromCloud: j['cloud'] == true,
    ));
  }
}

/// IFOOD AI. With Firebase set up it asks Claude (the `assistant` Cloud Function);
/// otherwise — and alongside, for recipe cards — it answers on the device from IFOOD's
/// own Signature recipes, Rescue My Dish fixes, Fridge To Feast matching and pantry swaps.
class IfoodAssistant {
  IfoodAssistant(this.repo, {required this.allRecipes, required this.location, required this.lang});
  final ContentRepository repo;
  final Future<List<Recipe>> Function() allRecipes;
  final String location;
  final String lang;

  static const _problems = <String, List<String>>{
    'rice_hard': ['rice is hard', 'rice hard', 'hard rice', 'crunchy rice', 'rice is crunchy', 'undercooked rice', 'rice still hard'],
    'burnt': ['burnt', 'burned', 'scorched', 'stuck to the bottom', 'burning smell'],
    'salty': ['salty', 'too much salt', 'oversalted', 'over salted'],
    'spicy': ['too spicy', 'too hot', 'too much pepper', 'too much chilli', 'too much chili'],
    'watery': ['watery', 'runny', 'too thin', 'too much water'],
    'thick': ['too thick', 'gloopy', 'stodgy', 'thickened too much'],
    'bland': ['bland', 'tasteless', 'no taste', 'no flavour', 'no flavor', 'lacks flavour', 'lacks flavor'],
    'dry': ['too dry', 'dried out', 'is dry'],
  };

  static String? rescueProblem(String q) {
    final n = ' ${normalize(q)} ';
    for (final e in _problems.entries) {
      if (e.value.any((w) => n.contains(' ${normalize(w)} ') || n.contains(normalize(w)))) return e.key;
    }
    return null;
  }

  static final _cookRe = RegExp(r"\b(cook this|cook that|cook it|start cooking|let s cook|lets cook|i want to cook|cook now)\b");
  static final _haveRe = RegExp(r'(?:cook|make|do) with (.+)|i (?:have|got) (.+)|(?:using|from) (?:only |just )?(.+?) (?:in my fridge|at home)');
  static final _swapRe = RegExp(r'(?:substitute|swap|replacement|alternative|instead of|replace)(?: for| of)? (.+)|where (?:can|do) i (?:find|buy|get) (.+?)(?: in .+)?$');

  Future<String?> _cloud(List<ChatTurn> history, String q) async {
    if (!FirebaseBootstrap.ready) return null;
    try {
      final msgs = [
        for (final h in history.where((h) => h.userText != null || (h.reply?.text.isNotEmpty ?? false)))
          h.userText != null ? {'role': 'user', 'content': h.userText} : {'role': 'assistant', 'content': h.reply!.text},
        {'role': 'user', 'content': q},
      ];
      final res = await FirebaseFunctions.instance
          .httpsCallable('assistant', options: HttpsCallableOptions(timeout: const Duration(seconds: 60)))
          .call({'messages': msgs, 'language': lang, 'location': location});
      final text = '${(res.data as Map)['text'] ?? ''}'.trim();
      return text.isEmpty ? null : text;
    } catch (e) {
      debugPrint('Cloud assistant unavailable: $e');
      return null;
    }
  }

  Future<AssistantReply> ask(String question, List<ChatTurn> history) async {
    final q = question.trim();
    final n = normalize(q);
    // "Cook this" / "start cooking": hand the dish to the Chef tab (Ask AI never cooks).
    if (_cookRe.hasMatch(n)) {
      final rest = n.replaceAll(_cookRe, ' ').replaceAll(RegExp(r'\b(the|a|an|it|this|that|now|please|lets|let s|me)\b'), ' ').trim();
      Recipe? dish;
      if (rest.isNotEmpty) {
        final f = (await repo.recipes(RecipeQuery(search: rest), limit: 1)).items;
        if (f.isNotEmpty) dish = f.first;
      }
      if (dish == null) {
        for (final h in history.reversed) {
          final rs = h.reply?.recipes ?? const <Recipe>[];
          if (rs.isNotEmpty) {
            dish = rs.first;
            break;
          }
        }
      }
      if (dish != null) {
        return AssistantReply(textKey: 'ai_open_in_chef_text', args: {'dish': dish.title}, recipes: [dish], actions: const [AssistantAction.chef]);
      }
      return const AssistantReply(textKey: 'ai_which_dish');
    }
    final cloud = await _cloud(history, q);
    final local = await _local(q, n);
    if (cloud != null) {
      return AssistantReply(text: cloud, recipes: local.recipes, actions: local.actions, fromCloud: true);
    }
    return local;
  }

  Future<AssistantReply> _local(String q, String n) async {
    // 1. Rescue a dish.
    final p = rescueProblem(q);
    if (p != null) {
      final variant = p == 'rice_hard' ? 'rice' : (n.contains('rice') ? 'rice' : 'sauce');
      return AssistantReply(
        textKey: 'ai_rescue_intro',
        args: {'problem': p},
        lines: [for (var i = 1; i <= 3; i++) 'rescue_${p}_${variant}_$i|rescue_${p}_$i'],
        actions: const [AssistantAction.rescue],
      );
    }
    // 2. Swaps / where to find.
    final sm = _swapRe.firstMatch(n);
    if (sm != null) {
      final item = (sm.group(1) ?? sm.group(2) ?? '').replaceAll(RegExp(r'\b(the|a|an|some)\b'), '').trim();
      final page = await repo.searchPantry(item, limit: 1);
      if (page.items.isNotEmpty) {
        final it = page.items.first;
        final sw = it.swapFor(location == 'other' ? 'uk' : location);
        if (sw != null && !sw.isOriginal) {
          return AssistantReply(textKey: 'ai_swap', args: {
            'item': it.name,
            'swap': sw.swapName,
            'shop': sw.shop,
            'price': formatMoney(sw.price, location == 'other' ? 'uk' : location),
            'pct': sw.authenticity,
            'note': sw.note,
          }, actions: const [AssistantAction.pantry]);
        }
        return AssistantReply(textKey: 'ai_swap_original', args: {'item': it.name, 'shop': sw?.shop ?? ''}, actions: const [AssistantAction.pantry]);
      }
    }
    // 3. "What can I cook with …"
    final hm = _haveRe.firstMatch(n);
    if (hm != null) {
      final raw = hm.group(1) ?? hm.group(2) ?? hm.group(3) ?? '';
      final items = raw
          .split(RegExp(r',| and | & | plus '))
          .map((s) => s.replaceAll(RegExp(r'\b(some|a|an|the|my|fridge|leftover|leftovers)\b'), '').trim())
          .where((s) => s.length > 1)
          .toList();
      if (items.isNotEmpty) {
        final matches = await FridgeMatcher.match(
          recipes: (await allRecipes()).where((r) => !r.isDrink),
          have: items.toSet(),
          location: location,
          pantryFor: (_) async => {},
          minPercent: 34,
        );
        final scored = matches.isNotEmpty
            ? matches.map((m) => m.recipe).take(3).toList()
            : (await allRecipes()).where((r) => items.any((i) => r.ingredients.any((g) => covers(i, g.name)))).take(3).toList();
        if (scored.isNotEmpty) {
          return AssistantReply(textKey: 'ai_cook_with', args: {'items': items.join(', ')}, recipes: scored, actions: const [AssistantAction.fridge]);
        }
      }
    }
    // 4. Budget / planning.
    if (RegExp(r'\b(budget|cheap|afford|save money|low cost|£|\$|naira|cedi)\b').hasMatch(n) || q.contains('£') || q.contains(r'$')) {
      return const AssistantReply(textKey: 'ai_budget', actions: [AssistantAction.budget]);
    }
    if (RegExp(r'\b(plan|planner|meal plan|this week)\b').hasMatch(n)) {
      return const AssistantReply(textKey: 'ai_plan', actions: [AssistantAction.planner, AssistantAction.budget]);
    }
    // 5. Recipe search with craving filters.
    var filter = RecipeFilter.all;
    if (n.contains('spicy') || n.contains('hot')) filter = RecipeFilter.spicy;
    if (n.contains('quick') || n.contains('fast') || n.contains('30 min')) filter = RecipeFilter.quick;
    if (n.contains('vegetarian') || n.contains('veggie') || n.contains('vegan')) filter = RecipeFilter.vegetarian;
    if (n.contains('sweet') || n.contains('dessert')) filter = RecipeFilter.sweet;
    final drink = RegExp(r'\b(drink|drinks|juice|tea|coffee|smoothie)\b').hasMatch(n);
    final terms = n
        .replaceAll(
            RegExp(r'\b(something|anything|i|want|would|like|to|a|an|the|recipe|recipes|for|how|make|cook|me|show|give|please|can|you|some|dish|dishes|food|tonight|today|what|shall|we|should|is|good|and|with|spicy|hot|quick|fast|vegetarian|veggie|vegan|sweet|dessert|drink|drinks|easy|dinner|lunch|breakfast|ideas|idea|of|in|on|my|family|for)\b'),
            ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final kind = drink ? RecipeKind.drink : RecipeKind.food;
    var found = (await repo.recipes(RecipeQuery(search: terms, filter: filter, kind: kind), limit: 3)).items;
    if (found.isEmpty && terms.isNotEmpty) {
      found = (await repo.recipes(RecipeQuery(filter: filter, kind: kind), limit: 3)).items;
      if (found.isNotEmpty && filter == RecipeFilter.all) {
        return AssistantReply(textKey: 'ai_not_found', args: {'q': terms}, actions: const [AssistantAction.search]);
      }
    }
    if (found.isEmpty) {
      return AssistantReply(textKey: 'ai_not_found', args: {'q': terms.isEmpty ? q : terms}, actions: const [AssistantAction.search]);
    }
    return AssistantReply(textKey: terms.isEmpty ? 'ai_ideas' : 'ai_found', args: {'q': terms}, recipes: found);
  }
}
