import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../widgets/ifee_mascot.dart';
import '../models/country.dart';
import '../models/filters.dart';
import '../models/recipe.dart';
import '../services/analytics_service.dart';
import '../state/content_provider.dart';
import '../state/recipe_pager.dart';
import '../state/settings_provider.dart';
import '../widgets/recipe_card.dart';
import '../widgets/search_fallback.dart';
import '../services/auth_service.dart';
import '../state/library_provider.dart';
import '../widgets/sheets.dart';
import 'login_screen.dart';

/// Signature carousel + search any dish + filters + infinite "Explore all".
class CountryDetailScreen extends StatefulWidget {
  const CountryDetailScreen({super.key, required this.countryId, this.initialSearch});
  final String countryId;
  final String? initialSearch;

  @override
  State<CountryDetailScreen> createState() => _CountryDetailScreenState();
}

class _CountryDetailScreenState extends State<CountryDetailScreen> {
  late RecipePager _signature;
  late RecipePager _explore;
  final _scroll = ScrollController();
  final _sigScroll = ScrollController();
  late final TextEditingController _search = TextEditingController(text: widget.initialSearch ?? '');
  RecipeFilter _filter = RecipeFilter.all;
  Timer? _debounce;
  String _loggedQuery = '';

  @override
  void initState() {
    super.initState();
    final content = context.read<ContentProvider>();
    _signature = RecipePager(content.repo, RecipeQuery(countryId: widget.countryId, filter: RecipeFilter.signature),
        pageSize: 10, onLoaded: content.remember)
      ..loadMore();
    _explore = RecipePager(content.repo, _query(), onLoaded: content.remember)
      ..addListener(_logSearch)
      ..loadMore();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) _explore.loadMore();
    });
    _sigScroll.addListener(() {
      if (_sigScroll.position.pixels > _sigScroll.position.maxScrollExtent - 300) _signature.loadMore();
    });
  }

  RecipeQuery _query() => RecipeQuery(
        countryId: widget.countryId,
        filter: _filter,
        kind: _filter == RecipeFilter.drinks ? RecipeKind.drink : RecipeKind.food,
        search: _search.text,
      );

  void _logSearch() {
    final q = _search.text.trim();
    if (q.isEmpty || !_explore.loadedOnce || _explore.loading || q == _loggedQuery) return;
    _loggedQuery = q;
    context.read<AnalyticsService>().dishSearched(q, widget.countryId, _explore.items.length);
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      if (mounted) setState(() => _explore.setQuery(_query()));
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _signature.dispose();
    _explore.dispose();
    _scroll.dispose();
    _sigScroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _switchCountry(Country c, String q) {
    context.read<SettingsProvider>().selectCountry(c.id);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => CountryDetailScreen(countryId: c.id, initialSearch: q)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = context.watch<ContentProvider>();
    final country = content.country(widget.countryId);
    if (country == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final t = Theme.of(context);
    final lang = context.lang;
    final searching = _search.text.trim().isNotEmpty;

    return Scaffold(
      body: CustomScrollView(controller: _scroll, slivers: [
        SliverAppBar(
          pinned: true,
          expandedHeight: 236,
          backgroundColor: t.colorScheme.surface,
          title: Text(country.localizedName(lang)),
          flexibleSpace: FlexibleSpaceBar(
            collapseMode: CollapseMode.pin,
            background: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, kToolbarHeight, 16, 6),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(Ds.rHero),
                    boxShadow: Ds.shadow(context),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        t.colorScheme.surfaceContainerLowest,
                        Color.lerp(country.primaryColor, t.colorScheme.surfaceContainerLowest, 0.86)!,
                      ],
                    ),
                  ),
                  padding: const EdgeInsets.all(20),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                        CapsLabel(country.region.isEmpty ? country.name : '${country.region} · ${country.name}'),
                        const SizedBox(height: 4),
                        Text(country.greeting, style: t.textTheme.headlineMedium),
                        Text(country.greetingMeaning, style: t.textTheme.bodyMedium?.copyWith(color: Ds.grey)),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: Ds.blue.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
                          child: Text(
                            context.tr('measured_in_${country.measurementDefault.name}').toUpperCase(),
                            style: const TextStyle(color: Ds.blue, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.8),
                          ),
                        ),
                      ]),
                    ),
                    Text(country.flagEmoji, style: const TextStyle(fontSize: 64)),
                  ]),
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(child: _CommunityActions(country: country)),
        // A. Signature dishes — horizontal, paginated, no fixed length.
        if (country.signature) ...[
        SliverToBoxAdapter(
          child: SectionHeader(context.tr('signature_dishes_from', {'country': country.localizedName(lang)})),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 236,
            child: ListenableBuilder(
              listenable: _signature,
              builder: (ctx, _) => ListView.separated(
                controller: _sigScroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: _signature.items.length + (_signature.hasMore ? 1 : 0),
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (ctx, i) => i >= _signature.items.length
                    ? const SizedBox(width: 60, child: Center(child: CircularProgressIndicator()))
                    : RecipeCard(recipe: _signature.items[i], width: 180, imageHeight: 140),
              ),
            ),
          ),
        ),
        ],
        // B. Explore all / search any dish — only once a country has verified recipes.
        if (country.signature) ...[
        SliverToBoxAdapter(child: SectionHeader(context.tr('explore_all'))),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              controller: _search,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: context.tr('search_any_dish_in', {'adjective': country.adjective}),
                suffixIcon: searching
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _search.clear();
                          _onSearchChanged('');
                        },
                      )
                    : null,
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
              children: [
                for (final f in RecipeFilter.values.where((f) => f != RecipeFilter.community))
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(context.tr(f.l10nKey)),
                      selected: _filter == f,
                      onSelected: (_) => setState(() {
                        _filter = f;
                        _explore.setQuery(_query());
                      }),
                    ),
                  ),
              ],
            ),
          ),
        ),
        ListenableBuilder(
          listenable: _explore,
          builder: (ctx, _) {
            if (_explore.loadedOnce && _explore.items.isEmpty && !_explore.loading) {
              return SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                sliver: SliverToBoxAdapter(
                  child: searching
                      ? SearchFallback(
                          query: _search.text,
                          country: country,
                          kind: _filter == RecipeFilter.drinks ? RecipeKind.drink : RecipeKind.food,
                          onSwitchCountry: _switchCountry,
                        )
                      : _NoFilterMatch(onReset: () => setState(() {
                            _filter = RecipeFilter.all;
                            _explore.setQuery(_query());
                          })),
                ),
              );
            }
            return SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
              sliver: SliverList.builder(
                itemCount: _explore.items.length + 1,
                itemBuilder: (ctx, i) {
                  if (i == _explore.items.length) {
                    if (!_explore.hasMore && searching) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextButton.icon(
                          icon: const Icon(Icons.add_circle_outline_rounded),
                          label: Text(context.tr('cant_find_request', {'dish': _search.text.trim()})),
                          onPressed: () => showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            builder: (_) => SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                              child: SearchFallback(
                                query: _search.text,
                                country: country,
                                kind: _filter == RecipeFilter.drinks ? RecipeKind.drink : RecipeKind.food,
                                onSwitchCountry: (c, q) {
                                  Navigator.pop(context);
                                  _switchCountry(c, q);
                                },
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                    return LoadMoreIndicator(pager: _explore);
                  }
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: RecipeTile(recipe: _explore.items[i]),
                  );
                },
              ),
            );
          },
        ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ]),
    );
  }
}

class _NoFilterMatch extends StatelessWidget {
  const _NoFilterMatch({required this.onReset});
  final VoidCallback onReset;
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            const Text('🍽️', style: TextStyle(fontSize: 36)),
            const SizedBox(height: 8),
            Text(context.tr('filter_no_match'), textAlign: TextAlign.center),
            TextButton(onPressed: onReset, child: Text(context.tr('show_all_dishes'))),
          ]),
        ),
      );
}

/// Request a dish + "Be the first to add a recipe" (every country; prominent for
/// countries that aren't fully curated yet).
class _CommunityActions extends StatelessWidget {
  const _CommunityActions({required this.country});
  final Country country;

  Future<void> _request(BuildContext context) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('request_a_dish')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(hintText: ctx.tr('request_dish_hint', {'adjective': country.adjective})),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(ctx.tr('send'))),
        ],
      ),
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    await context.read<ContentProvider>().repo.requestDish(
        dishName: name, countryId: country.id, type: 'food', userId: context.read<AuthService>().uid);
    if (!context.mounted) return;
    context.read<LibraryProvider>().addRequest(dishName: name, countryId: country.id, type: 'food');
    context.read<AnalyticsService>().dishRequested(name, country.id, 'food');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('request_thanks', {'dish': name}))));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final buttons = Wrap(spacing: 10, runSpacing: 8, children: [
      FilledButton.icon(
        onPressed: () => _request(context),
        icon: const Icon(Icons.how_to_vote_outlined),
        label: Text(context.tr('request_a_dish')),
      ),
      OutlinedButton.icon(
        onPressed: () => showAddRecipeSheet(context, country),
        icon: const Icon(Icons.add_rounded),
        label: Text(context.tr('be_first_to_add')),
      ),
    ]);
    if (country.signature) {
      return Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 0), child: buttons);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 0),
      child: Card(
        color: t.colorScheme.surfaceContainerLowest,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const IfeeMascot(pose: IfeePose.thinking, dimension: 76),
              const SizedBox(width: 8),
              Expanded(child: Text(context.tr('coming_soon_title'), style: t.textTheme.titleLarge)),
            ]),
            const SizedBox(height: 6),
            Text(context.tr('coming_soon_body', {'country': country.localizedName(context.lang)}), style: t.textTheme.bodyLarge),
            const SizedBox(height: 4),
            Text(context.tr('coming_soon_sub'), style: t.textTheme.bodySmall),
            const SizedBox(height: 12),
            buttons,
          ]),
        ),
      ),
    );
  }
}

/// "Be the first to add a recipe" — submitted for review before it appears in the app.
Future<void> showAddRecipeSheet(BuildContext context, Country country) async {
  if (!await requireLogin(context, 'login_reason_add_recipe') || !context.mounted) return;
  final name = TextEditingController();
  final ings = TextEditingController();
  final steps = TextEditingController();
  var drink = false;
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(ctx.tr('add_recipe_title', {'country': country.localizedName(ctx.lang)}), style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(ctx.tr('add_recipe_sub'), style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text(ctx.tr('dish'))),
                ButtonSegment(value: true, label: Text(ctx.tr('drink'))),
              ],
              selected: {drink},
              onSelectionChanged: (v) => set(() => drink = v.first),
            ),
            const SizedBox(height: 12),
            TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: ctx.tr('dish_name'))),
            const SizedBox(height: 10),
            TextField(controller: ings, minLines: 3, maxLines: 8, decoration: InputDecoration(labelText: ctx.tr('ingredients_one_per_line'))),
            const SizedBox(height: 10),
            TextField(controller: steps, minLines: 3, maxLines: 10, decoration: InputDecoration(labelText: ctx.tr('steps_one_per_line'))),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty || ings.text.trim().isEmpty || steps.text.trim().isEmpty) {
                  ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(ctx.tr('add_recipe_missing'))));
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: Text(ctx.tr('send_for_review')),
            ),
          ]),
        ),
      ),
    ),
  );
  if (sent != true || !context.mounted) return;
  final auth = context.read<AuthService>();
  await context.read<ContentProvider>().repo.submitRecipe(
        countryId: country.id,
        dishName: name.text.trim(),
        ingredients: ings.text.trim(),
        steps: steps.text.trim(),
        kind: drink ? 'drink' : 'food',
        userId: auth.uid,
        authorName: auth.displayName,
      );
  if (context.mounted) {
    context.read<LibraryProvider>().addRequest(dishName: name.text.trim(), countryId: country.id, type: drink ? 'submitted_drink' : 'submitted_food');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('add_recipe_thanks'))));
  }
}

/// "Coming Soon — We're verifying recipes with cooks from [country]" + Request Dish.
class ComingSoonCard extends StatelessWidget {
  const ComingSoonCard({super.key, required this.country});
  final Country country;
  @override
  Widget build(BuildContext context) => _CommunityActions(country: country);
}
