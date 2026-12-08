// Builds the dish_ingredients rows for Supabase from IFOOD's bundled dishes.
// Run: dart run tool/allergy/export_dish_ingredients.dart > build/dish_ingredients.json
import 'dart:convert';
import 'dart:io';

import 'package:ifood/services/allergen_rules.dart';

void main() {
  final rows = <String, Map<String, dynamic>>{};
  final traits = (jsonDecode(File('tool/allergy/visual_traits.json').readAsStringSync()) as Map)..remove('_about');
  String key(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  void add(String name, List<String> aliases, String? country, List<String> ings, {bool overwrite = false}) {
    if (name.trim().isEmpty || ings.isEmpty) return;
    final k = key(name);
    if (rows.containsKey(k) && !overwrite) {
      (rows[k]!['aliases'] as Set<String>).addAll(aliases);
      return;
    }
    final common = <String>{}, hidden = <String>{};
    for (final i in ings) {
      final (c, m) = allergensOf(i);
      common.addAll(c.map((a) => a.name));
      hidden.addAll(m.map((a) => a.name));
    }
    hidden.removeAll(common);
    rows[k] = {
      'dish_name': name,
      'aliases': {...aliases},
      'country': country,
      'ingredients': ings,
      'common_allergens': common.toList()..sort(),
      'hidden_allergens': hidden.toList()..sort(),
      'visual_traits': null,
    };
  }

  for (final d in jsonDecode(File('assets/data/dishes.json').readAsStringSync()) as List) {
    add('${d['name']}', [for (final a in (d['aliases'] as List? ?? const [])) '$a'], d['countryId'] as String?,
        [for (final i in (d['ingredients'] as List? ?? const [])) '${(i as Map)['name']}']);
  }
  for (final f in Directory('assets/data/recipes').listSync().whereType<File>()) {
    for (final r in jsonDecode(f.readAsStringSync()) as List) {
      add('${r['title']}', const [], r['countryId'] as String?, [for (final i in (r['ingredients'] as List? ?? const [])) '${(i as Map)['name']}'],
          overwrite: true);
    }
  }
  for (final d in (jsonDecode(File('assets/data/allergy_dishes.json').readAsStringSync()) as Map)['dishes'] as List) {
    add('${d['name']}', [for (final a in (d['aliases'] as List? ?? const [])) '$a'], null, [for (final i in d['ingredients'] as List) '${(i as List)[0]}']);
  }
  traits.forEach((name, t) {
    final k = key('$name');
    final match = rows[k] ??
        rows.values.where((r) => (r['aliases'] as Set<String>).any((a) => key(a) == k)).firstOrNull ??
        rows.entries.where((e) => e.key.length >= 5 && k.length >= 5 && (e.key.contains(k) || k.contains(e.key))).map((e) => e.value).firstOrNull;
    if (match != null) match['visual_traits'] = t;
  });
  stdout.write(jsonEncode([
    for (final r in rows.values) {...r, 'aliases': (r['aliases'] as Set<String>).toList()},
  ]));
}
