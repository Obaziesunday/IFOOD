import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/recipe.dart';
import '../services/allergy_checker.dart';
import '../services/picks.dart';
import '../state/allergy_provider.dart';
import '../state/content_provider.dart';
import '../state/cook_session_provider.dart';
import '../state/library_provider.dart';
import '../state/settings_provider.dart';
import '../widgets/food_image.dart';
import '../widgets/ifee_icon.dart';
import '../widgets/recipe_card.dart';
import 'cook_mode_screen.dart';
import 'home_screen.dart' show MatchBadge;

/// Chef tab — "Your Personal Chef": Cook Now · Chef Mode · My Recipes · Chef Picks for Tonight.
/// Not a chat: cooking happens one step at a time in Cook Mode (with "Ask Chef while cooking").
/// Dishes with the cook's saved allergens (NOT SAFE) are never shown here.
class ChefScreen extends StatefulWidget {
  const ChefScreen({super.key});
  @override
  State<ChefScreen> createState() => _ChefScreenState();
}

class _ChefScreenState extends State<ChefScreen> {
  List<(Recipe, int)> _picks = const [];
  List<Recipe> _mine = const [];
  String? _key;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lib = context.watch<LibraryProvider>();
    final allergies = context.watch<AllergyProvider>();
    final key =
        '${lib.history.length}|${allergies.profile.allergens.length}|${allergies.profile.custom.length}|${lib.fridge.length}';
    if (key != _key) {
      _key = key;
      _load();
    }
  }

  bool _unsafe(Recipe r) {
    final p = context.read<AllergyProvider>().profile;
    if (p.isEmpty) return false;
    final h = AllergyChecker.recipeHits(r, p);
    return h.definite.isNotEmpty || (p.strict && h.possible.isNotEmpty);
  }

  Future<void> _load() async {
    final content = context.read<ContentProvider>();
    final lib = context.read<LibraryProvider>();
    final session = context.read<CookSessionProvider>();
    final busy = {session.recipe?.id, session.queued?.id};
    final picks = (await personalPicks(context, count: 6, mainsOnly: true, perCountry: 1)).where((e) => !busy.contains(e.$1.id)).take(3).toList();
    if (!mounted) return;
    final mine = (await content.recipes(lib.history.map((h) => h.recipeId).toSet().take(20).toList()))
        .where((r) => !_unsafe(r))
        .toList();
    if (!mounted) return;
    setState(() {
      _picks = picks;
      _mine = mine;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final session = context.watch<CookSessionProvider>();
    final settings = context.watch<SettingsProvider>();
    final live = session.active && session.recipe != null && !_unsafe(session.recipe!) ? session.recipe : null;
    final queued = session.queued != null && !_unsafe(session.queued!) ? session.queued : null;

    Widget title(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
      child: Text(text, style: t.textTheme.titleLarge),
    );

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.tr('chef_title'), style: t.textTheme.headlineMedium),
                    const SizedBox(height: 4),
                    Text(context.tr('chef_sub'), style: t.textTheme.bodyLarge?.copyWith(color: Ds.grey)),
                  ],
                ),
              ),
              const IfeeIcon(pose: IfeePose.bowl, dimension: 96),
            ],
          ),

          // a) Cook Now
          title(context.tr('cook_now_title')),
          if (live != null) ...[
            _CookNowCard(
              recipe: live,
              line:
                  '${context.tr('step_x_of_y', {'x': session.stepIndex + 1, 'y': live.steps.length})}'
                  '${session.step != null ? ' • ${shortStep(session.step!)}' : ''}',
              progress: session.progress,
              button: context.tr('resume'),
              onTap: () =>
                  Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const CookModeScreen())),
            ),
            if (queued != null && queued.id != live.id) ...[
              const SizedBox(height: 10),
              _CookNowCard(
                recipe: queued,
                line: context.tr('chef_sent_from_ai'),
                button: context.tr('start_cooking'),
                onTap: () => startCooking(context, queued),
              ),
            ],
          ] else if (queued != null)
            _CookNowCard(
              recipe: queued,
              line: context.tr('chef_sent_from_ai'),
              button: context.tr('start_cooking'),
              onTap: () => startCooking(context, queued),
            )
          else
            SoftCard(
              child: Row(
                children: [
                  const IfeeIcon(pose: IfeePose.waving, dimension: 64),
                  const SizedBox(width: 12),
                  Expanded(child: Text(context.tr('chef_nothing_cooking'), style: t.textTheme.bodyLarge)),
                ],
              ),
            ),

          // b) Chef Mode
          title(context.tr('chef_mode')),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(gradient: Ds.blueGradient, borderRadius: BorderRadius.circular(14)),
                  child: const Icon(Icons.record_voice_over_rounded, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.tr('hands_free_cooking'), style: t.textTheme.titleMedium),
                      Text(context.tr('voice_auto_timers'), style: t.textTheme.bodySmall?.copyWith(color: Ds.grey)),
                    ],
                  ),
                ),
                Switch(value: settings.voice, onChanged: settings.setVoice),
              ],
            ),
          ),

          // c) My Recipes
          title(context.tr('my_recipes')),
          ...() {
            final mine = [?live, ..._mine.where((r) => r.id != live?.id)];
            if (mine.isEmpty) {
              return [Text(context.tr('my_recipes_empty'), style: t.textTheme.bodyMedium?.copyWith(color: Ds.grey))];
            }
            return [
              for (final r in mine)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: RecipeTile(
                    recipe: r,
                    trailing: IconButton(
                      tooltip: context.tr(r.id == live?.id ? 'resume' : 'cook_this'),
                      icon: const Icon(Icons.play_circle_fill_rounded, color: Ds.blue, size: 32),
                      onPressed: () => r.id == live?.id
                          ? Navigator.of(
                              context,
                              rootNavigator: true,
                            ).push(MaterialPageRoute(builder: (_) => const CookModeScreen()))
                          : startCooking(context, r),
                    ),
                  ),
                ),
            ];
          }(),

          // d) Chef Picks for Tonight
          title(context.tr('chef_picks_tonight')),
          Text(context.tr('chef_picks_sub'), style: t.textTheme.bodySmall?.copyWith(color: Ds.grey)),
          const SizedBox(height: 10),
          if (_picks.isEmpty)
            const Center(child: IfeeLoading(size: IfeeSize.small))
          else
            for (final (r, m) in _picks)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SoftCard(
                  onTap: () => openRecipe(context, r),
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      Stack(
                        children: [
                          FoodImage(recipe: r, width: 84, height: 84, radius: 14, emojiSize: 36),
                          Positioned(
                            left: 4,
                            top: 4,
                            child: Transform.scale(scale: 0.85, alignment: Alignment.topLeft, child: MatchBadge(m)),
                          ),
                        ],
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.localizedTitle(context.lang), style: t.textTheme.titleSmall),
                            const SizedBox(height: 2),
                            Text(
                              '${context.read<ContentProvider>().country(r.countryId)?.flagEmoji ?? ''} ${timeLabel(context, r.totalMin)}',
                              style: t.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        onPressed: () => startCooking(context, r),
                        child: Text(context.tr('cook_this')),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _CookNowCard extends StatelessWidget {
  const _CookNowCard({required this.recipe, required this.line, required this.button, required this.onTap, this.progress});
  final Recipe recipe;
  final String line;
  final String button;
  final VoidCallback onTap;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final country = context.read<ContentProvider>().country(recipe.countryId);
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          FoodImage(recipe: recipe, width: 96, height: 96, radius: 14, emojiSize: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  recipe.localizedTitle(context.lang),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.titleMedium,
                ),
                Text('${country?.flagEmoji ?? ''} ${country?.localizedName(context.lang) ?? ''}', style: t.textTheme.bodySmall),
                const SizedBox(height: 4),
                Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.bodySmall?.copyWith(color: Ds.grey),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (progress != null) ...[
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 6,
                            color: Ds.orange,
                            backgroundColor: Ds.line,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('${(progress! * 100).round()}%', style: t.textTheme.labelLarge),
                      const SizedBox(width: 8),
                    ] else
                      const Spacer(),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                      onPressed: onTap,
                      child: Text(button),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
