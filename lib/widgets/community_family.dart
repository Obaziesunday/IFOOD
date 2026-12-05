import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/family_recipe.dart';
import '../models/page.dart';
import '../screens/grandma_capture_screen.dart';
import '../screens/taste_passport_screen.dart' show FamilyRecipeTile;
import '../state/v23_providers.dart';

/// Country Detail: "Family Recipes" — Community-level Grandma Mode recipes only
/// (Private and Family recipes never appear here). Paginated with "Load more".
class CommunityFamilyRecipes extends StatefulWidget {
  const CommunityFamilyRecipes({super.key, required this.countryId});
  final String countryId;
  @override
  State<CommunityFamilyRecipes> createState() => _CommunityFamilyRecipesState();
}

class _CommunityFamilyRecipesState extends State<CommunityFamilyRecipes> {
  final List<FamilyRecipe> _items = [];
  Object? _cursor;
  bool _more = true, _loading = false;
  int _sig = -1;

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    final repo = context.read<FamilyProvider>().repo;
    setState(() => _loading = true);
    try {
      final p = await repo.community(widget.countryId, cursor: reset ? null : _cursor, limit: kPageSize);
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(p.items.where((r) => r.privacy == FamilyPrivacy.community));
        _cursor = p.cursor;
        _more = p.hasMore;
      });
    } catch (_) {
      _more = false;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fam = context.watch<FamilyProvider>();
    final sig = fam.all.where((r) => r.countryId == widget.countryId).fold<int>(0, (a, r) => a ^ r.updatedAt.millisecondsSinceEpoch ^ r.privacy.index);
    if (sig != _sig) {
      _sig = sig;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load(reset: true));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr('gm_family_recipes'), style: Ds.serif(22)),
        const SizedBox(height: 4),
        Text(context.tr('gm_community_sub'), style: const TextStyle(color: Ds.grey)),
        const SizedBox(height: 10),
        for (final r in _items) FamilyRecipeTile(recipe: r, readOnly: r.ownerId != fam.uid && fam.byId(r.id) == null),
        if (_more && _items.isNotEmpty)
          TextButton(onPressed: _loading ? null : _load, child: Text(context.tr('load_more'))),
        if (_items.isEmpty && !_loading)
          SoftCard(
            color: Ds.peach,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GrandmaCaptureScreen())),
            child: Row(children: [
              const Icon(Icons.mic_rounded),
              const SizedBox(width: 10),
              Expanded(child: Text(context.tr('gm_be_first_family'))),
            ]),
          ),
      ]),
    );
  }
}
