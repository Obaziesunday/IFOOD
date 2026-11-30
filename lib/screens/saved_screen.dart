import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/recipe.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../widgets/ifee_icon.dart';
import '../widgets/recipe_card.dart';
import 'shell.dart';

/// Saved tab: every recipe you saved, newest first.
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
    final t = Theme.of(context);
    final lib = context.watch<LibraryProvider>();
    final key = lib.saved.join(',');
    if (key != _key) {
      _key = key;
      context.read<ContentProvider>().recipes(lib.saved).then((rs) {
        if (mounted) setState(() => _items = rs);
      });
    }
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false, title: Text(context.tr('nav_saved'))),
      body: lib.saved.isEmpty
          ? ListView(padding: const EdgeInsets.all(24), children: [
              const Center(child: IfeeIcon(pose: IfeePose.bowl, dimension: 140)),
              const SizedBox(height: 12),
              Text(context.tr('saved_empty'), textAlign: TextAlign.center, style: t.textTheme.titleMedium),
              const SizedBox(height: 16),
              Center(
                child: FilledButton.icon(
                  onPressed: () => Shell.goToTab(context, Shell.countries),
                  icon: const Icon(Icons.public_rounded),
                  label: Text(context.tr('explore_countries')),
                ),
              ),
            ])
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: _items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, i) => RecipeTile(
                recipe: _items[i],
                trailing: IconButton(
                  tooltip: context.tr('remove'),
                  icon: const Icon(Icons.favorite_rounded, color: Ds.badgeRed),
                  onPressed: () => lib.toggleSaved(_items[i].id),
                ),
              ),
            ),
    );
  }
}
