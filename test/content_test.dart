import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ifood/data/local_content_repository.dart';
import 'package:ifood/models/filters.dart';
import 'package:ifood/models/recipe.dart';
import 'package:ifood/widgets/video_player.dart';

/// Checks the real bundled content loads and meets the PRD minimums.
void main() {
  final repo = LocalContentRepository(reader: (p) async => File(p).readAsString());

  test('10 signature countries, each with signatures + community dishes and drinks', () async {
    final countries = (await repo.countries()).where((c) => c.signature).toList();
    expect(countries.length, 10);
    for (final c in countries) {
      final sig = await repo.recipes(RecipeQuery(countryId: c.id, filter: RecipeFilter.signature), limit: 1000);
      final all = await repo.recipes(RecipeQuery(countryId: c.id), limit: 5000);
      final drinks = await repo.recipes(RecipeQuery(countryId: c.id, kind: RecipeKind.drink), limit: 5000);
      expect(sig.items.length, greaterThanOrEqualTo(5), reason: c.id);
      // Every dish ships: the curated Signature recipes plus the rest of the country's dishes.
      expect(all.items.length, greaterThan(sig.items.length), reason: c.id);
      expect(all.items.first.isSignature, isTrue, reason: c.id);
      expect(drinks.items.length, greaterThanOrEqualTo(2), reason: c.id);
      for (final r in sig.items) {
        expect(r.steps.length, greaterThanOrEqualTo(6), reason: r.id);
        expect(r.translations.keys, containsAll(['fr', 'es', 'pt', 'pcm', 'hi']), reason: r.id);
      }
    }
  });

  test('pantry engine finds scotch bonnet with UK swap', () async {
    final p = await repo.searchPantry('scotch bonnet');
    expect(p.items, isNotEmpty);
    expect(p.items.any((i) => i.swapFor('uk') != null), isTrue);
  });

  testWidgets('recipe without a video renders no video section', (tester) async {
    const r = Recipe(id: 'x', countryId: 'nigeria', title: 'X', slug: 'x');
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: VideoSection(recipe: r))));
    expect(find.byType(RecipeVideoPlayer), findsNothing);
    expect(tester.getSize(find.byType(VideoSection)), Size.zero);
  });
}
