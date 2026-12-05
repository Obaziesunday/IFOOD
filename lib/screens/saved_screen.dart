import '../state/v23_providers.dart';
import 'taste_passport_screen.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/recipe.dart';
import '../services/dish_facts.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../widgets/food_image.dart';
import '../widgets/ifee_icon.dart';
import '../widgets/recipe_card.dart';
import 'home_screen.dart' show CreamSearchBar, PillTabs;
import 'shell.dart';

/// Saved tab — "Your Recipe Box": saved count, every saved dish, and shelves by category.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});
  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  List<Recipe> _items = const [];
  String _key = '';

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final key = lib.saved.join(',');
    if (key != _key) {
      _key = key;
      context.read<ContentProvider>().recipes(lib.saved).then((rs) {
        if (mounted) setState(() => _items = rs);
      });
    }
    final shelves = <DishTab, List<Recipe>>{};
    for (final r in _items) {
      (shelves[DishTab.of(r)] ??= []).add(r);
    }
    return ColoredBox(
      color: Ds.cream,
      child: SafeArea(
        bottom: false,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
          const CreamSearchBar(),
          const SizedBox(height: 14),
          PillTabs(
            labels: [context.tr('tab_for_you'), context.tr('tab_discover'), context.tr('nav_saved')],
            active: 2,
            onTap: (i) {
              if (i == 0) Shell.goToTab(context, Shell.home);
              if (i == 1) Shell.goToTab(context, Shell.countries);
            },
          ),
          const SizedBox(height: 22),
          Text(context.tr('recipe_box_title'), style: Ds.serif(30)),
          const SizedBox(height: 6),
          Text(context.tr('recipe_box_sub'), style: const TextStyle(color: Ds.grey, fontSize: 15.5)),
          const SizedBox(height: 18),
          _BoxRow(
            color: Ds.peach,
            icon: Icons.mic_rounded,
            label: context.tr('gm_family_recipes'),
            count: '${context.watch<FamilyProvider>().all.length}',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FamilyRecipesScreen())),
          ),
          const SizedBox(height: 10),
          _BoxRow(
            color: Ds.mint,
            icon: Icons.badge_rounded,
            label: context.tr('tp_title'),
            count: '',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TastePassportScreen())),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(color: Ds.blush, borderRadius: BorderRadius.circular(Ds.rCard)),
            child: Row(children: [
              const Icon(Icons.bookmark_rounded, color: Ds.red),
              const SizedBox(width: 12),
              Expanded(child: Text(context.tr('saved_recipes'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
              Text('${lib.saved.length}', style: const TextStyle(color: Ds.red, fontSize: 17, fontWeight: FontWeight.w700)),
            ]),
          ),
          const SizedBox(height: 10),
          if (lib.saved.isEmpty) ...[
            const SizedBox(height: 16),
            const Center(child: IfeeIcon(pose: IfeePose.bowl, dimension: 120)),
            const SizedBox(height: 10),
            Text(context.tr('saved_empty'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 14),
            Center(
              child: FilledButton(
                onPressed: () => Shell.goToTab(context, Shell.countries),
                child: Text(context.tr('explore_countries')),
              ),
            ),
          ] else
            for (var i = 0; i < _items.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: RecipeRow(recipe: _items[i], tint: i.isEven ? Ds.creamDeep : const Color(0xFFEEF2EA)),
              ),
          if (shelves.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text(context.tr('browse_by_shelf'), style: Ds.serif(24)),
            const SizedBox(height: 12),
            for (final e in shelves.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => _ShelfScreen(title: context.tr(e.key.l10nKey), recipes: e.value),
                  )),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      FoodImage(recipe: e.value.first, width: 64, height: 64, radius: 14, emojiSize: 28),
                      const SizedBox(width: 14),
                      Expanded(child: Text(context.tr(e.key.l10nKey), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
                      Text('${e.value.length}', style: const TextStyle(color: Ds.grey, fontSize: 16)),
                      const Icon(Icons.chevron_right_rounded, color: Ds.ink),
                    ]),
                  ),
                ),
              ),
          ],
        ]),
      ),
    );
  }
}

/// Cream list row: square thumbnail, title + servings, chevron.
class RecipeRow extends StatelessWidget {
  const RecipeRow({super.key, required this.recipe, this.tint = Ds.creamDeep, this.onTap});
  final Recipe recipe;
  final Color tint;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: tint,
        borderRadius: BorderRadius.circular(Ds.rCard),
        child: InkWell(
          borderRadius: BorderRadius.circular(Ds.rCard),
          onTap: onTap ?? () => openRecipe(context, recipe),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              FoodImage(recipe: recipe, width: 72, height: 72, radius: 12, emojiSize: 32),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(recipe.localizedTitle(context.lang),
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(context.tr('n_servings', {'n': recipe.servings}), style: const TextStyle(color: Ds.grey, fontSize: 14.5)),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: Ds.ink),
            ]),
          ),
        ),
      );
}

class _ShelfScreen extends StatelessWidget {
  const _ShelfScreen({required this.title, required this.recipes});
  final String title;
  final List<Recipe> recipes;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          itemCount: recipes.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, i) => RecipeRow(recipe: recipes[i]),
        ),
      );
}


class _BoxRow extends StatelessWidget {
  const _BoxRow({required this.color, required this.icon, required this.label, required this.count, required this.onTap});
  final Color color;
  final IconData icon;
  final String label;
  final String count;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: color,
        borderRadius: BorderRadius.circular(Ds.rCard),
        child: InkWell(
          borderRadius: BorderRadius.circular(Ds.rCard),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: Row(children: [
              Icon(icon, color: Ds.ink),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
              if (count.isNotEmpty) Text(count, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const Icon(Icons.chevron_right_rounded, color: Ds.ink),
            ]),
          ),
        ),
      );
}
