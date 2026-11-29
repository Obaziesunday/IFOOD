import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/text_utils.dart';
import '../models/country.dart';
import '../models/filters.dart';
import '../models/recipe.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import 'recipe_card.dart';

/// Shown instead of an empty "No results": cross-country hint, request/vote,
/// and closest matches. Never renders an empty state.
class SearchFallback extends StatefulWidget {
  const SearchFallback({
    super.key,
    required this.query,
    required this.country,
    required this.kind,
    this.onSwitchCountry,
  });

  final String query;
  final Country? country;
  final RecipeKind kind;
  final void Function(Country country, String query)? onSwitchCountry;

  @override
  State<SearchFallback> createState() => _SearchFallbackState();
}

class _SearchFallbackState extends State<SearchFallback> {
  List<Recipe> _closest = const [];
  List<Recipe> _elsewhere = const [];
  bool _loading = true;
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant SearchFallback old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query || old.country?.id != widget.country?.id) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _requested = false;
    });
    final content = context.read<ContentProvider>();
    final repo = content.repo;
    final q = widget.query;
    final cid = widget.country?.id;
    // 1. Does another country have it?
    var elsewhere = <Recipe>[];
    if (cid != null) {
      final g = await repo.recipes(RecipeQuery(search: q, kind: widget.kind), limit: 6);
      elsewhere = g.items.where((r) => r.countryId != cid).toList();
    }
    // 2. Closest matches here, by searching each word, then ranking by similarity.
    final found = <String, Recipe>{};
    final toks = tokens(q).where((t) => t.length >= 3).toList()..sort((a, b) => b.length.compareTo(a.length));
    for (final t in toks.take(3)) {
      final page = await repo.recipes(RecipeQuery(countryId: cid, search: t, kind: widget.kind), limit: 10);
      for (final r in page.items) {
        found[r.id] = r;
      }
      for (final pre in [if (t.length > 4) t.substring(0, 4), if (t.length > 3) t.substring(0, 3)]) {
        if (found.length >= 4) break;
        final p2 = await repo.recipes(RecipeQuery(countryId: cid, search: pre, kind: widget.kind), limit: 6);
        for (final r in p2.items) {
          found[r.id] = r;
        }
      }
    }
    if (found.length < 3) {
      final page = await repo.recipes(
          RecipeQuery(countryId: cid, filter: RecipeFilter.signature, kind: widget.kind), limit: 6);
      for (final r in page.items) {
        found.putIfAbsent(r.id, () => r);
      }
    }
    final closest = found.values.toList()
      ..sort((a, b) => similarity(q, b.title).compareTo(similarity(q, a.title)));
    content.remember([...closest, ...elsewhere]);
    if (!mounted) return;
    setState(() {
      _elsewhere = elsewhere;
      _closest = closest.take(6).toList();
      _loading = false;
    });
  }

  Future<void> _request() async {
    final c = widget.country;
    final type = widget.kind == RecipeKind.drink ? 'drink' : 'food';
    await context.read<ContentProvider>().repo.requestDish(
          dishName: widget.query.trim(),
          countryId: c?.id ?? 'any',
          type: type,
          userId: context.read<AuthService>().uid,
        );
    if (!mounted) return;
    context.read<AnalyticsService>().dishRequested(widget.query.trim(), c?.id ?? 'any', type);
    context.read<LibraryProvider>().addRequest(dishName: titleCase(widget.query.trim()), countryId: c?.id ?? 'any', type: type);
    setState(() => _requested = true);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final content = context.read<ContentProvider>();
    final dish = titleCase(widget.query.trim());
    final other = _elsewhere.isEmpty ? null : content.country(_elsewhere.first.countryId);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (other != null && widget.country != null)
        Card(
          color: other.primaryColor.withValues(alpha: 0.1),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Text(other.flagEmoji, style: const TextStyle(fontSize: 34)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    context.tr('is_from_other_country', {'dish': dish, 'adjective': other.adjective}),
                    style: t.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 6),
                  FilledButton.tonal(
                    onPressed: () => widget.onSwitchCountry?.call(other, widget.query),
                    child: Text(context.tr('switch_to_country', {'country': other.localizedName(context.lang)})),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      if (other != null) const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.how_to_vote_rounded, color: t.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(context.tr('dont_have_yet', {'dish': dish}), style: t.textTheme.titleMedium)),
            ]),
            const SizedBox(height: 6),
            Text(context.tr('want_us_to_add'), style: t.textTheme.bodyMedium),
            const SizedBox(height: 12),
            _requested
                ? Row(children: [
                    Icon(Icons.check_circle_rounded, color: t.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text(context.tr('request_thanks', {'dish': dish}))),
                  ])
                : Wrap(spacing: 10, runSpacing: 8, children: [
                    FilledButton.icon(
                      onPressed: _request,
                      icon: const Icon(Icons.thumb_up_alt_rounded),
                      label: Text(context.tr('vote_for_it')),
                    ),
                    OutlinedButton(onPressed: _request, child: Text(context.tr('request_this_dish'))),
                  ]),
          ]),
        ),
      ),
      const SizedBox(height: 16),
      if (_loading)
        const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
      else if (_closest.isNotEmpty) ...[
        Text(
          context.tr('closest_matches', {'list': _closest.take(2).map((r) => r.localizedTitle(context.lang)).join(', ')}),
          style: t.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        for (final r in _closest)
          Padding(padding: const EdgeInsets.only(bottom: 10), child: RecipeTile(recipe: r)),
      ],
      if (_elsewhere.isNotEmpty && widget.country == null) ...[
        for (final r in _elsewhere)
          Padding(padding: const EdgeInsets.only(bottom: 10), child: RecipeTile(recipe: r)),
      ],
    ]);
  }
}
