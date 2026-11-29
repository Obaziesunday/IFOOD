import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../models/recipe.dart';
import '../state/content_provider.dart';
import '../state/settings_provider.dart';
import '../state/taste_provider.dart';
import '../widgets/food_image.dart';
import '../widgets/recipe_card.dart';
import '../widgets/sheets.dart';
import 'recipe_detail_screen.dart';
import 'search_screen.dart';
import 'shell.dart';
import 'splash_screen.dart';

const kLocations = [
  ('uk', '🇬🇧', 'loc_uk'),
  ('us', '🇺🇸', 'loc_us'),
  ('ng', '🇳🇬', 'loc_ng'),
  ('gh', '🇬🇭', 'loc_gh'),
  ('other', '🌍', 'loc_other'),
];

const kCravingChips = [
  ('spicy', '🌶️'),
  ('comfort', '🍲'),
  ('quick', '⚡'),
  ('impress', '✨'),
  ('home', '🏠'),
  ('healthy', '🥗'),
  ('adventure', '🧭'),
  ('street', '🛺'),
  ('sweet', '🍰'),
];

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;
  final Set<String> _cravings = {};
  final _typed = TextEditingController();
  List<Recipe> _trending = const [];
  String _city = '';

  @override
  void initState() {
    super.initState();
    _loadTrending();
  }

  Future<void> _loadTrending() async {
    final content = context.read<ContentProvider>();
    final loc = context.read<SettingsProvider>().location;
    final t = await content.repo.trending(loc);
    final rs = await content.recipes(t.recipeIds);
    if (mounted) {
      setState(() {
        _trending = rs;
        _city = t.city;
      });
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    _typed.dispose();
    super.dispose();
  }

  void _finish({Recipe? open, String? search}) {
    final s = context.read<SettingsProvider>();
    s.setCravings(_cravings.toList());
    context.read<TasteProvider>().applyCravings(_cravings.toList());
    s.completeOnboarding();
    final nav = Navigator.of(context);
    nav.pushReplacement(MaterialPageRoute(builder: (_) => const Shell()));
    if (open != null) {
      context.read<ContentProvider>().remember([open]);
      nav.push(MaterialPageRoute(builder: (_) => RecipeDetailScreen(recipeId: open.id, initial: open)));
    } else if (search != null && search.trim().isNotEmpty) {
      nav.push(MaterialPageRoute(builder: (_) => SearchScreen(initialQuery: search)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
            child: Row(children: [
              const IfoodLogo(size: 26),
              const Spacer(),
              IconButton(
                tooltip: context.tr('language'),
                icon: const Icon(Icons.language_rounded),
                onPressed: () => showLanguageSheet(context),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(children: [
              for (var i = 0; i < 2; i++)
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.only(right: 6),
                    height: 5,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: i <= _page ? t.colorScheme.primary : t.colorScheme.outlineVariant,
                    ),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: PageView(
              controller: _pages,
              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: (p) => setState(() => _page = p),
              children: [_locationPage(context), _cravingPage(context)],
            ),
          ),
        ]),
      ),
    );
  }

  Widget _locationPage(BuildContext context) {
    final t = Theme.of(context);
    final s = context.watch<SettingsProvider>();
    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [
      Text(context.tr('where_do_you_live'), style: t.textTheme.headlineMedium),
      const SizedBox(height: 6),
      Text(context.tr('where_do_you_live_sub'), style: t.textTheme.bodyLarge),
      const SizedBox(height: 22),
      for (final (code, flag, key) in kLocations)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                  color: s.location == code ? t.colorScheme.primary : t.colorScheme.outlineVariant,
                  width: s.location == code ? 2 : 1),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              leading: Text(flag, style: const TextStyle(fontSize: 30)),
              title: Text(context.tr(key), style: t.textTheme.titleMedium),
              trailing: s.location == code
                  ? Icon(Icons.check_circle_rounded, color: t.colorScheme.primary)
                  : const Icon(Icons.circle_outlined),
              onTap: () {
                s.setLocation(code);
                _loadTrending();
              },
            ),
          ),
        ),
      const SizedBox(height: 14),
      FilledButton(
        onPressed: () => _pages.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOut),
        child: Text(context.tr('continue')),
      ),
    ]);
  }

  Widget _cravingPage(BuildContext context) {
    final t = Theme.of(context);
    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [
      Text(context.tr('what_are_you_craving'), style: t.textTheme.headlineMedium),
      const SizedBox(height: 6),
      Text(context.tr('craving_sub'), style: t.textTheme.bodyLarge),
      const SizedBox(height: 18),
      Wrap(spacing: 8, runSpacing: 10, children: [
        for (final (key, emoji) in kCravingChips)
          FilterChip(
            label: Text('$emoji  ${context.tr('craving_$key')}'),
            selected: _cravings.contains(key),
            onSelected: (v) => setState(() => v ? _cravings.add(key) : _cravings.remove(key)),
          ),
      ]),
      const SizedBox(height: 18),
      TextField(
        controller: _typed,
        textInputAction: TextInputAction.search,
        onSubmitted: (v) => _finish(search: v),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.edit_rounded),
          hintText: context.tr('type_your_own'),
        ),
      ),
      if (_trending.isNotEmpty) ...[
        const SizedBox(height: 26),
        Text(context.tr('trending_suggestions'), style: t.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          context.tr('popular_in_city', {
            'city': _city,
            'list': _trending.take(3).map((r) => r.localizedTitle(context.lang)).join(', '),
          }),
          style: t.textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        for (final r in _trending)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: InkWell(
                onTap: () => _finish(open: r),
                child: Row(children: [
                  FoodImage(recipe: r, width: 92, height: 72, radius: 0, emojiSize: 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.localizedTitle(context.lang), style: t.textTheme.titleSmall),
                      Text(
                        '${context.read<ContentProvider>().country(r.countryId)?.flagEmoji ?? ''}  ${timeLabel(context, r.totalMin)}',
                        style: t.textTheme.bodySmall,
                      ),
                    ]),
                  ),
                  if (r.hasVideo) const Padding(padding: EdgeInsets.only(right: 8), child: PlayBadge(size: 22)),
                  const Icon(Icons.chevron_right_rounded),
                  const SizedBox(width: 8),
                ]),
              ),
            ),
          ),
      ],
      const SizedBox(height: 18),
      FilledButton(onPressed: () => _finish(), child: Text(context.tr('start_cooking_journey'))),
      TextButton(
        onPressed: () => _pages.previousPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
        child: Text(context.tr('back')),
      ),
    ]);
  }
}
