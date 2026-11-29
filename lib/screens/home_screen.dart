import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../models/country.dart';
import '../models/filters.dart';
import '../models/recipe.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/settings_provider.dart';
import '../state/taste_provider.dart';
import '../widgets/recipe_card.dart';
import '../widgets/sheets.dart';
import '../services/auth_service.dart';
import 'all_countries_screen.dart';
import 'budget_screen.dart';
import 'country_detail_screen.dart';
import 'fridge_screen.dart';
import 'login_screen.dart';
import 'rescue_screen.dart';
import 'shell.dart';
import 'pantry_search_screen.dart';
import 'search_screen.dart';

void openCountry(BuildContext context, Country c, {String? search}) {
  context.read<SettingsProvider>().selectCountry(c.id);
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => CountryDetailScreen(countryId: c.id, initialSearch: search)));
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Recipe> _popular = const [];
  List<Recipe> _recommended = const [];
  List<Recipe> _trending = const [];
  String _city = '';
  (Recipe loved, Recipe suggestion)? _because;
  String? _loadedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.watch<SettingsProvider>();
    final taste = context.watch<TasteProvider>();
    final key = '${s.countryId}|${s.location}|${taste.weights.hashCode}|${taste.lastLovedRecipeId}';
    if (key != _loadedFor) {
      _loadedFor = key;
      _load();
    }
  }

  Future<void> _load() async {
    final content = context.read<ContentProvider>();
    final s = context.read<SettingsProvider>();
    final taste = context.read<TasteProvider>();
    final repo = content.repo;
    final ordered = taste.orderCountries(content.countries.map((c) => c.id).toList());

    final popular = s.countryId == null
        ? <Recipe>[]
        : (await repo.recipes(RecipeQuery(countryId: s.countryId, filter: RecipeFilter.signature))).items;

    final rec = <Recipe>[];
    for (final cid in ordered.where((id) => content.country(id)?.signature ?? false).take(3)) {
      rec.addAll((await repo.recipes(RecipeQuery(countryId: cid, filter: RecipeFilter.signature), limit: 6)).items);
    }
    rec.sort((a, b) => taste.score(b).compareTo(taste.score(a)));

    final tr = await repo.trending(s.location);
    final trending = await content.recipes(tr.recipeIds);

    (Recipe, Recipe)? because;
    final lovedId = taste.lastLovedRecipeId;
    if (lovedId != null) {
      final loved = await content.recipe(lovedId);
      if (loved != null) {
        Recipe? sug;
        for (final id in loved.relatedRecipeIds) {
          sug = await content.recipe(id);
          if (sug != null) break;
        }
        if (sug == null) {
          final tag = loved.tags.firstWhere((t) => t != 'gluten-free', orElse: () => loved.category);
          final cands = (await repo.recipes(RecipeQuery(search: tag), limit: 12)).items.where((r) => r.id != loved.id);
          sug = cands.isEmpty ? null : cands.first;
        }
        if (sug != null) because = (loved, sug);
      }
    }
    content.remember([...popular, ...rec, ...trending]);
    if (!mounted) return;
    setState(() {
      _popular = popular;
      _recommended = rec.take(10).toList();
      _trending = trending;
      _city = tr.city;
      _because = because;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final content = context.watch<ContentProvider>();
    final s = context.watch<SettingsProvider>();
    final taste = context.watch<TasteProvider>();
    final selected = content.country(s.countryId);
    final countries = taste
        .orderCountries(content.signatureCountries.map((c) => c.id).toList())
        .map(content.country)
        .whereType<Country>()
        .toList();
    final lang = context.lang;

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      selected != null ? '${selected.flagEmoji}  ${selected.greeting}' : context.tr('home_hello'),
                      style: t.textTheme.headlineSmall,
                    ),
                    Text(
                      selected != null ? selected.greetingMeaning : context.tr('tagline'),
                      style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                  ]),
                ),
                IconButton(
                  tooltip: context.tr('language'),
                  icon: const Icon(Icons.language_rounded),
                  onPressed: () => showLanguageSheet(context),
                ),
                _Avatar(),
              ]),
            ),
          ),
          const SliverToBoxAdapter(child: _HeadlineFeatures()),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen())),
                child: IgnorePointer(
                  child: TextField(
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: context.tr('search_dish_ingredient_country'),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SectionHeader(
              context.tr('cook_the_world'),
              subtitle: context.tr('pick_a_country'),
              action: context.tr('all_n_countries', {'n': content.countries.length}),
              onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AllCountriesScreen())),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 176,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: countries.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (ctx, i) => i == countries.length
                    ? _AllCountriesCard(total: content.countries.length)
                    : CountryCard(country: countries[i], selected: countries[i].id == s.countryId),
              ),
            ),
          ),
          if (selected != null && _popular.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SectionHeader(
                context.tr('popular_in_country', {'country': selected.localizedName(lang)}),
                action: context.tr('see_all'),
                onAction: () => openCountry(context, selected),
              ),
            ),
            _carousel(_popular),
          ],
          if (_because != null) ...[
            SliverToBoxAdapter(
              child: SectionHeader(context.tr('because_you_loved', {
                'dish': _because!.$1.localizedTitle(lang),
              })),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: RecipeTile(recipe: _because!.$2),
              ),
            ),
          ],
          if (_recommended.isNotEmpty) ...[
            SliverToBoxAdapter(child: SectionHeader(context.tr('recommended_for_you'), subtitle: _tasteLine(context))),
            _carousel(_recommended),
          ],
          if (_trending.isNotEmpty) ...[
            SliverToBoxAdapter(child: SectionHeader(context.tr('trending_in_city', {'city': _city}))),
            _carousel(_trending),
          ],
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
              child: _PantryPromo(),
            ),
          ),
        ]),
      ),
    );
  }

  String? _tasteLine(BuildContext context) {
    final sum = context.read<TasteProvider>().summary();
    final c = context.read<ContentProvider>().country(sum.topCountry);
    if (c == null) return null;
    if (sum.topTag != null) {
      return context.tr('taste_you_love_tag_country', {'tag': context.tr('tag_${sum.topTag}'), 'adjective': c.adjective});
    }
    return context.tr('taste_you_love_country', {'adjective': c.adjective});
  }

  Widget _carousel(List<Recipe> rs) => SliverToBoxAdapter(
        child: SizedBox(
          height: 236,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: rs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (ctx, i) => RecipeCard(recipe: rs[i], width: 180, imageHeight: 140),
          ),
        ),
      );
}

class CountryCard extends StatelessWidget {
  const CountryCard({super.key, required this.country, this.selected = false});
  final Country country;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = country;
    final onColor = c.primaryColor.computeLuminance() > 0.5 ? kInk : Colors.white;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      width: 150,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(kRadius),
        boxShadow: softShadow(context),
        border: selected ? Border.all(color: c.accentColor, width: 3) : null,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.primaryColor, Color.lerp(c.primaryColor, c.accentColor, 0.45)!],
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(kRadius),
          onTap: () => openCountry(context, c),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(c.flagEmoji, style: const TextStyle(fontSize: 30)),
                const Spacer(),
                Text(c.heroEmoji, style: const TextStyle(fontSize: 26)),
              ]),
              const Spacer(),
              Text(c.localizedName(context.lang),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w600, fontSize: 16, color: onColor)),
              Text(c.greeting,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: onColor.withValues(alpha: 0.85), fontSize: 12)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PantryPromo extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final loc = context.watch<SettingsProvider>().location;
    final saved = context.watch<LibraryProvider>().myPantry.length;
    return Card(
      color: t.colorScheme.secondary.withValues(alpha: 0.16),
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PantrySearchScreen())),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(children: [
            const Text('🧺', style: TextStyle(fontSize: 40)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.tr('pantry_engine'), style: t.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(context.tr('pantry_engine_promo_$loc'), style: t.textTheme.bodyMedium),
                if (saved > 0)
                  Text(context.tr('my_pantry_count', {'n': saved}), style: t.textTheme.bodySmall),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded),
          ]),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final t = Theme.of(context);
    final photo = auth.photoBytes;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => Shell.goToTab(context, 4),
        child: CircleAvatar(
          radius: 18,
          backgroundColor: t.colorScheme.primary,
          backgroundImage: photo == null ? null : MemoryImage(photo),
          child: photo != null
              ? null
              : Text(auth.displayName.isNotEmpty ? auth.displayName[0].toUpperCase() : '👤',
                  style: TextStyle(color: t.colorScheme.onPrimary, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}

/// Fridge To Feast · Eat On A Budget · Rescue My Dish — top of Home.
class _HeadlineFeatures extends StatelessWidget {
  const _HeadlineFeatures();

  @override
  Widget build(BuildContext context) {
    Future<void> go(Widget screen, {String? loginReason}) async {
      if (loginReason != null && !await requireLogin(context, loginReason)) return;
      if (context.mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(children: [
        _FeatureCard(
          emoji: '🧊',
          title: context.tr('fridge_to_feast'),
          body: context.tr('fridge_card_sub'),
          colors: const [Color(0xFF2E7D6B), Color(0xFF58B09C)],
          onTap: () => go(const FridgeScreen(), loginReason: 'login_reason_fridge'),
          big: true,
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: _FeatureCard(
              emoji: '💷',
              title: context.tr('eat_on_a_budget'),
              body: context.tr('budget_card_sub'),
              colors: const [Color(0xFF8A5A00), Color(0xFFE0A43B)],
              onTap: () => go(const BudgetScreen(), loginReason: 'login_reason_budget'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _FeatureCard(
              emoji: '🛟',
              title: context.tr('rescue_my_dish'),
              body: context.tr('rescue_card_sub'),
              colors: const [Color(0xFFB23A2E), Color(0xFFE56B4E)],
              onTap: () => go(const RescueScreen()),
            ),
          ),
        ]),
      ]),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.emoji,
    required this.title,
    required this.body,
    required this.colors,
    required this.onTap,
    this.big = false,
  });
  final String emoji, title, body;
  final List<Color> colors;
  final VoidCallback onTap;
  final bool big;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(kRadius),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight)),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(big ? 18 : 14),
            child: big
                ? Row(children: [
                    Text(emoji, style: const TextStyle(fontSize: 40)),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, style: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w700, fontSize: 19, color: Colors.white)),
                        const SizedBox(height: 2),
                        Text(body, style: const TextStyle(color: Colors.white, fontSize: 13)),
                      ]),
                    ),
                    const Icon(Icons.arrow_forward_rounded, color: Colors.white),
                  ])
                : SizedBox(
                    height: 112,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(emoji, style: const TextStyle(fontSize: 28)),
                      const Spacer(),
                      Text(title, style: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w700, fontSize: 15, color: Colors.white)),
                      Text(body, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
                    ]),
                  ),
          ),
        ),
      ),
    );
  }
}

class _AllCountriesCard extends StatelessWidget {
  const _AllCountriesCard({required this.total});
  final int total;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SizedBox(
      width: 150,
      child: Card(
        child: InkWell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AllCountriesScreen())),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('🌍', style: TextStyle(fontSize: 32)),
              const Spacer(),
              Text(context.tr('all_n_countries', {'n': total}), style: t.textTheme.titleSmall),
              Text(context.tr('search_any_country'), style: t.textTheme.bodySmall),
            ]),
          ),
        ),
      ),
    );
  }
}
