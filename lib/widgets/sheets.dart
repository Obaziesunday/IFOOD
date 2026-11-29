import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../models/filters.dart';
import '../models/plan.dart';
import '../models/recipe.dart';
import '../services/analytics_service.dart';
import '../state/content_provider.dart';
import '../state/planner_provider.dart';
import '../state/recipe_pager.dart';
import '../state/settings_provider.dart';
import '../screens/all_countries_screen.dart';
import '../screens/country_detail_screen.dart' show ComingSoonCard;
import 'recipe_card.dart';
import 'search_fallback.dart';

const kDayKeys = ['day_mon', 'day_tue', 'day_wed', 'day_thu', 'day_fri', 'day_sat', 'day_sun'];

/// Language picker used from onboarding (globe icon) and Settings.
Future<void> showLanguageSheet(BuildContext context) => showModalBottomSheet(
      context: context,
      builder: (ctx) => const SafeArea(child: LanguageList(compact: true)),
    );

class LanguageList extends StatelessWidget {
  const LanguageList({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>();
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(context.tr('language'), style: Theme.of(context).textTheme.titleLarge),
        ),
        for (final l in kLanguages)
          RadioListTile<String>(
            value: l.code,
            groupValue: s.lang,
            onChanged: (v) {
              if (v == null) return;
              s.setLang(v);
              context.read<AnalyticsService>().languageChanged(v);
            },
            title: Text('${l.flag}  ${l.nativeName}'),
            subtitle: l.nativeName == l.englishName ? null : Text(l.englishName),
          ),
      ],
    );
  }
}

/// Add-to-plan: choose day + lunch/dinner for this week.
Future<void> showAddToPlanSheet(BuildContext context, Recipe recipe) async {
  final planner = context.read<PlannerProvider>();
  final today = DateTime.now().weekday - 1;
  var day = planner.week == mondayOf(DateTime.now()) ? today : 0;
  var meal = MealType.dinner;
  final added = await showModalBottomSheet<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ctx.tr('add_to_plan'), style: Theme.of(ctx).textTheme.titleLarge),
            Text(recipe.localizedTitle(ctx.lang), style: Theme.of(ctx).textTheme.bodyMedium),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (var i = 0; i < 7; i++)
                ChoiceChip(label: Text(ctx.tr(kDayKeys[i])), selected: day == i, onSelected: (_) => set(() => day = i)),
            ]),
            const SizedBox(height: 12),
            SegmentedButton<MealType>(
              segments: [
                ButtonSegment(value: MealType.lunch, label: Text(ctx.tr('lunch')), icon: const Icon(Icons.wb_sunny_outlined)),
                ButtonSegment(value: MealType.dinner, label: Text(ctx.tr('dinner')), icon: const Icon(Icons.nightlight_outlined)),
              ],
              selected: {meal},
              onSelectionChanged: (v) => set(() => meal = v.first),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(ctx.tr('add_to_day', {'day': ctx.tr(kDayKeys[day]), 'meal': ctx.tr(meal.name)})),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
  if (added == true && context.mounted) {
    planner.setMeal(day, meal, recipe.id);
    context.read<AnalyticsService>().planCreated(recipe.id, day, meal.name);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(context.tr('added_to_plan', {'day': context.tr(kDayKeys[day]), 'meal': context.tr(meal.name)})),
    ));
  }
}

/// Planner slot picker: country → any recipe (signature or community), with search.
Future<Recipe?> showRecipePicker(BuildContext context, {String? initialCountryId}) => showModalBottomSheet<Recipe>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.88,
        child: _RecipePicker(initialCountryId: initialCountryId),
      ),
    );

class _RecipePicker extends StatefulWidget {
  const _RecipePicker({this.initialCountryId});
  final String? initialCountryId;
  @override
  State<_RecipePicker> createState() => _RecipePickerState();
}

class _RecipePickerState extends State<_RecipePicker> {
  late String _country;
  late RecipePager _pager;
  final _scroll = ScrollController();
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    final content = context.read<ContentProvider>();
    _country = widget.initialCountryId ?? content.signatureCountries.first.id;
    _pager = RecipePager(content.repo, RecipeQuery(countryId: _country), onLoaded: content.remember)..loadMore();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) _pager.loadMore();
    });
  }

  @override
  void dispose() {
    _pager.dispose();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _update() => _pager.setQuery(RecipeQuery(countryId: _country, search: _search.text));

  @override
  Widget build(BuildContext context) {
    final content = context.read<ContentProvider>();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(context.tr('pick_a_dish'), style: Theme.of(context).textTheme.titleLarge),
        ),
      ),
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final c in [
              if (!(content.country(_country)?.signature ?? true)) content.country(_country)!,
              ...content.signatureCountries,
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text('${c.flagEmoji} ${c.localizedName(context.lang)}'),
                  selected: c.id == _country,
                  onSelected: (_) {
                    setState(() => _country = c.id);
                    _update();
                  },
                ),
              ),
            ActionChip(
              avatar: const Icon(Icons.public_rounded, size: 18),
              label: Text(context.tr('more_countries')),
              onPressed: () async {
                final c = await pickCountry(context);
                if (c != null) {
                  setState(() => _country = c.id);
                  _update();
                }
              },
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
        child: TextField(
          controller: _search,
          onChanged: (_) => _update(),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: context.tr('search_any_dish_in', {'adjective': content.country(_country)?.adjective ?? ''}),
          ),
        ),
      ),
      Expanded(
        child: ListenableBuilder(
          listenable: _pager,
          builder: (context, _) {
            final sel = content.country(_country);
            if (sel != null && !sel.signature) {
              return ListView(padding: const EdgeInsets.all(16), children: [ComingSoonCard(country: sel)]);
            }
            if (_pager.loadedOnce && _pager.items.isEmpty && _search.text.trim().isNotEmpty) {
              return ListView(padding: const EdgeInsets.all(16), children: [
                SearchFallback(
                  query: _search.text,
                  country: content.country(_country),
                  kind: RecipeKind.food,
                  onSwitchCountry: (c, q) {
                    setState(() => _country = c.id);
                    _update();
                  },
                ),
              ]);
            }
            return ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: _pager.items.length + (_pager.hasMore ? 1 : 0),
              itemBuilder: (ctx, i) {
                if (i >= _pager.items.length) {
                  return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
                }
                final r = _pager.items[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: RecipeTile(
                    recipe: r,
                    onTap: () => Navigator.pop(context, r),
                    trailing: const Icon(Icons.add_circle_outline_rounded),
                  ),
                );
              },
            );
          },
        ),
      ),
    ]);
  }
}

/// Bottom-of-list loader row for infinite scroll.
class LoadMoreIndicator extends StatelessWidget {
  const LoadMoreIndicator({super.key, required this.pager});
  final RecipePager pager;
  @override
  Widget build(BuildContext context) {
    if (pager.loading) {
      return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
    }
    if (pager.hasMore) {
      return Center(child: TextButton(onPressed: pager.loadMore, child: Text(context.tr('load_more'))));
    }
    return const SizedBox(height: 24);
  }
}
