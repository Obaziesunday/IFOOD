import '../widgets/community_family.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../widgets/ifee_icon.dart';
import '../models/country.dart';
import '../models/recipe.dart';
import '../data/local_content_repository.dart';
import '../services/allergy_checker.dart';
import '../services/analytics_service.dart';
import '../services/dish_facts.dart';
import '../state/allergy_provider.dart';
import '../widgets/food_image.dart';
import 'cook_mode_screen.dart';
import '../state/content_provider.dart';
import '../state/settings_provider.dart';
import '../widgets/recipe_card.dart';
import '../widgets/search_fallback.dart';
import '../services/auth_service.dart';
import '../state/library_provider.dart';
import 'login_screen.dart';

/// Country page: header (flag, name, greeting, "X dishes"), the Signature dish, and every
/// dish in 5 tabs (empty tabs hidden) with search + Veggie / Budget / Allergy-safe / Quick.
class CountryDetailScreen extends StatefulWidget {
  const CountryDetailScreen({super.key, required this.countryId, this.initialSearch});
  final String countryId;
  final String? initialSearch;

  @override
  State<CountryDetailScreen> createState() => _CountryDetailScreenState();
}

enum DishFilter { veggie, budget, allergySafe, quick }

class _CountryDetailScreenState extends State<CountryDetailScreen> {
  List<Recipe>? _all;
  DishTab? _tab;
  final _filters = <DishFilter>{};
  late final TextEditingController _search = TextEditingController(text: widget.initialSearch ?? '');
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    context.read<ContentProvider>().countryDishes(widget.countryId).then((all) {
      if (mounted) setState(() => _all = all);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _switchCountry(Country c, String q) {
    context.read<SettingsProvider>().selectCountry(c.id);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => CountryDetailScreen(countryId: c.id, initialSearch: q)),
    );
  }

  bool _passes(Recipe r, String location, AllergyProfile allergies) {
    for (final f in _filters) {
      final ok = switch (f) {
        DishFilter.veggie => r.isVegetarian,
        DishFilter.budget => isBudget(r, location),
        DishFilter.allergySafe => allergies.isEmpty || AllergyChecker.recipeHits(r, allergies).definite.isEmpty,
        DishFilter.quick => r.isQuick,
      };
      if (!ok) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final content = context.watch<ContentProvider>();
    final country = content.country(widget.countryId);
    final t = Theme.of(context);
    if (country == null) return const Scaffold(body: Center(child: IfeeLoading()));
    final lang = context.lang;
    final location = context.watch<SettingsProvider>().location;
    final allergies = context.watch<AllergyProvider>().profile;
    final all = _all;
    final q = _search.text.trim();

    // Group by tab; hide empty tabs.
    final byTab = <DishTab, List<Recipe>>{};
    for (final r in all ?? const <Recipe>[]) {
      (byTab[DishTab.of(r)] ??= []).add(r);
    }
    final tabs = DishTab.values.where((d) => byTab[d]?.isNotEmpty ?? false).toList();
    final tab = q.isNotEmpty ? null : (tabs.contains(_tab) ? _tab : null);
    Iterable<Recipe> shown = all ?? const [];
    if (q.isNotEmpty) {
      final scored = shown.map((r) => (r, LocalContentRepository.score(r, q))).where((e) => e.$2 > 0).toList()
        ..sort((a, b) => b.$2.compareTo(a.$2));
      shown = scored.map((e) => e.$1);
    } else if (tab != null) {
      shown = byTab[tab]!;
    }
    final list = shown.where((r) => _passes(r, location, allergies)).toList();
    final signature = (all ?? const <Recipe>[]).where((r) => r.isSignature && !r.isDrink).toList();
    final count = all?.length ?? country.dishCount;

    return Scaffold(
      appBar: AppBar(title: Text(country.localizedName(lang))),
      body: CustomScrollView(slivers: [
        // Header: flag, country, greeting, "X dishes".
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Ds.rHero),
                gradient: Ds.blueGradient,
                boxShadow: Ds.shadow(context),
              ),
              padding: const EdgeInsets.all(20),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    CapsLabel(country.region.isEmpty ? country.name : '${country.region} · ${country.name}',
                        color: Colors.white.withValues(alpha: 0.8)),
                    const SizedBox(height: 4),
                    Text(country.greeting, style: t.textTheme.headlineMedium?.copyWith(color: Colors.white)),
                    Text(country.greetingMeaning, style: t.textTheme.bodyMedium?.copyWith(color: Colors.white.withValues(alpha: 0.85))),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                      child: Text(context.tr('n_dishes', {'n': count}),
                          style: const TextStyle(color: Ds.blueDeep, fontSize: 13, fontWeight: FontWeight.w700)),
                    ),
                  ]),
                ),
                Text(country.flagEmoji, style: const TextStyle(fontSize: 64)),
              ]),
            ),
          ),
        ),
        if (all == null)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(40), child: Center(child: IfeeLoading())))
        else ...[
          // The Signature dish, cookable straight away.
          for (final s in signature.take(1))
            SliverToBoxAdapter(child: _SignatureCard(recipe: s)),
          // Search this country.
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onChanged: (_) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 250), () => mounted ? setState(() {}) : null);
                },
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: context.tr('search_any_dish_in', {'adjective': country.adjective}),
                  suffixIcon: q.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
              ),
            ),
          ),
          // Tabs (empty ones hidden).
          if (q.isEmpty)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 54,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  children: [
                    _TabPill(
                      label: '${context.tr('tab_all')} · ${all.length}',
                      selected: tab == null,
                      onTap: () => setState(() => _tab = null),
                    ),
                    for (final d in tabs)
                      _TabPill(
                        label: '${context.tr(d.l10nKey)} · ${byTab[d]!.length}',
                        selected: tab == d,
                        onTap: () => setState(() => _tab = d),
                      ),
                  ],
                ),
              ),
            ),
          // Filters.
          SliverToBoxAdapter(
            child: SizedBox(
              height: 50,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                children: [
                  for (final f in DishFilter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(context.tr('dish_filter_${f.name}')),
                        selected: _filters.contains(f),
                        onSelected: (on) => setState(() => on ? _filters.add(f) : _filters.remove(f)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (list.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              sliver: SliverToBoxAdapter(
                child: q.isNotEmpty
                    ? SearchFallback(query: q, country: country, kind: RecipeKind.food, onSwitchCountry: _switchCountry)
                    : _NoFilterMatch(onReset: () => setState(_filters.clear)),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              sliver: SliverList.builder(
                itemCount: list.length,
                itemBuilder: (ctx, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: RecipeTile(recipe: list[i]),
                ),
              ),
            ),
          SliverToBoxAdapter(child: CommunityFamilyRecipes(countryId: country.id)),
          SliverToBoxAdapter(child: _CommunityActions(country: country)),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ]),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: selected ? Ds.blue : Ds.pillGrey,
            borderRadius: BorderRadius.circular(Ds.rPill),
            child: InkWell(
              borderRadius: BorderRadius.circular(Ds.rPill),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Center(
                  child: Text(label, style: TextStyle(color: selected ? Colors.white : Ds.ink, fontWeight: FontWeight.w600, fontSize: 13)),
                ),
              ),
            ),
          ),
        ),
      );
}

/// The country's Signature dish with "Cook This Signature".
class _SignatureCard extends StatelessWidget {
  const _SignatureCard({required this.recipe});
  final Recipe recipe;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final r = recipe;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: SoftCard(
        padding: EdgeInsets.zero,
        onTap: () => openRecipe(context, r),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Stack(children: [
            FoodImage(recipe: r, height: 170, radius: 0, emojiSize: 64),
            Positioned(
              left: 12,
              top: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(gradient: Ds.blueGradient, borderRadius: BorderRadius.circular(20)),
                child: Text('★ ${context.tr('badge_signature')}',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.localizedTitle(context.lang), style: t.textTheme.titleLarge),
              if ((r.description.isNotEmpty ? r.description : r.story).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(r.description.isNotEmpty ? r.description : r.story,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyMedium?.copyWith(color: Ds.grey)),
                ),
              const SizedBox(height: 6),
              Text('${timeLabel(context, r.totalMin)} • ${context.tr(difficultyKey(r))}', style: t.textTheme.bodySmall),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => startCooking(context, r),
                icon: const Icon(Icons.soup_kitchen_rounded),
                label: Text(context.tr('cook_this_signature')),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _NoFilterMatch extends StatelessWidget {
  const _NoFilterMatch({required this.onReset});
  final VoidCallback onReset;
  @override
  Widget build(BuildContext context) => SoftCard(
        padding: const EdgeInsets.all(18),
        child: Column(children: [
          const IfeeIcon(pose: IfeePose.bowl, dimension: 72),
          const SizedBox(height: 8),
          Text(context.tr('filter_no_match'), textAlign: TextAlign.center),
          TextButton(onPressed: onReset, child: Text(context.tr('show_all_dishes'))),
        ]),
      );
}

/// "Missing a dish?" Request it or add your own recipe (reviewed before it goes live).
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: SoftCard(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr('missing_a_dish'), style: t.textTheme.titleMedium),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 8, children: [
            FilledButton.tonalIcon(
              onPressed: () => _request(context),
              icon: const Icon(Icons.how_to_vote_outlined),
              label: Text(context.tr('request_a_dish')),
            ),
            OutlinedButton.icon(
              onPressed: () => showAddRecipeSheet(context, country),
              icon: const Icon(Icons.add_rounded),
              label: Text(context.tr('add_your_recipe')),
            ),
          ]),
        ]),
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

