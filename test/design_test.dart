import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ifood/data/local_content_repository.dart';
import 'package:ifood/models/filters.dart';
import 'package:ifood/services/ifood_assistant.dart';
import 'package:ifood/widgets/ifee_icon.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Ifee: one set of renders — every pose exists as an asset', (t) async {
    for (final p in IfeePose.values) {
      expect(File(IfeeIcon.asset(p)).existsSync(), isTrue, reason: p.name);
    }
    expect(File(IfeeIcon.asset(IfeePose.waving, faceOnly: true)).existsSync(), isTrue);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Wrap(children: [
            for (final p in IfeePose.values)
              for (final s in IfeeSize.values) IfeeIcon(pose: p, size: s),
          ]),
        ),
      ),
    ));
    expect(find.byType(IfeeIcon), findsNWidgets(IfeePose.values.length * IfeeSize.values.length));
    expect(t.takeException(), isNull);
  });

  group('IFOOD AI (on-device answers)', () {
    final repo = LocalContentRepository(reader: (p) async => File(p).readAsString());
    final ai = IfoodAssistant(repo, allRecipes: () async => (await repo.recipes(const RecipeQuery(), limit: 1000)).items, location: 'uk', lang: 'en');

    test('"cook this" never cooks in chat: it offers Open in Chef with the dish', () async {
      final first = await ai.ask('jollof rice', const []);
      expect(first.recipes, isNotEmpty);
      final r = await ai.ask('cook this', [const ChatTurn.user('jollof rice'), ChatTurn.ifee(first)]);
      expect(r.actions, [AssistantAction.chef]);
      expect(r.recipes.single.id, first.recipes.first.id);
      final named = await ai.ask("Let's cook egusi soup", const []);
      expect(named.actions, [AssistantAction.chef]);
      expect(named.recipes.single.title.toLowerCase(), contains('egusi'));
    });

    test('rescue question → 3-step fix + Rescue action', () async {
      final r = await ai.ask('My stew is too salty', const []);
      expect(r.textKey, 'ai_rescue_intro');
      expect(r.args['problem'], 'salty');
      expect(r.lines.length, 3);
      expect(r.actions, contains(AssistantAction.rescue));
      expect(IfoodAssistant.rescueProblem('Something spicy and quick'), isNull);
    });

    test('what can I cook with … → recipes', () async {
      final r = await ai.ask('What can I cook with chicken and rice?', const []);
      expect(r.recipes, isNotEmpty);
    });

    test('substitute → pantry swap for the user location', () async {
      final r = await ai.ask('Substitute for scotch bonnet', const []);
      expect(r.textKey, anyOf('ai_swap', 'ai_swap_original'));
      expect(r.actions, contains(AssistantAction.pantry));
    });

    test('craving → Signature recipes; unknown dish → request', () async {
      final r = await ai.ask('Something spicy and quick', const []);
      expect(r.recipes, isNotEmpty);
      expect(r.recipes.every((x) => x.isSignature), isTrue);
      final u = await ai.ask('Show me zzqx pudding', const []);
      expect(u.textKey, 'ai_not_found');
    });
  });
}
