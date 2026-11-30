import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/plan.dart';
import '../models/recipe.dart';
import '../services/auth_service.dart';
import '../state/content_provider.dart';
import '../state/cook_session_provider.dart';
import '../state/library_provider.dart';
import '../state/planner_provider.dart';
import '../state/taste_provider.dart';
import '../widgets/food_image.dart';
import '../widgets/ifee_icon.dart';
import '../widgets/recipe_card.dart';
import 'ai_chat_screen.dart';
import 'all_countries_screen.dart';
import 'cook_mode_screen.dart';
import 'search_screen.dart';
import 'shell.dart';

String formattedDate(BuildContext context, DateTime d) {
  final lang = context.lang == 'pcm' ? 'en' : context.lang;
  try {
    return DateFormat('EEEE, MMM d', lang).format(d);
  } catch (_) {
    return DateFormat('EEEE, MMM d', 'en').format(d);
  }
}

String greetingKey(DateTime now) => now.hour < 12 ? 'good_morning' : (now.hour < 17 ? 'good_afternoon' : 'good_evening');

/// Items for the bell: live cook, today's plan, dishes to rate, requests in review.
List<(IconData, String, VoidCallback)> updates(BuildContext context) {
  final out = <(IconData, String, VoidCallback)>[];
  final session = context.read<CookSessionProvider>();
  final lib = context.read<LibraryProvider>();
  final planner = context.read<PlannerProvider>();
  final content = context.read<ContentProvider>();
  if (session.active && session.recipe != null) {
    out.add((
      Icons.soup_kitchen_rounded,
      context.tr('update_cooking', {
        'dish': session.recipe!.localizedTitle(context.lang),
        'x': session.stepIndex + 1,
        'y': session.recipe!.steps.length,
      }),
      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CookModeScreen())),
    ));
  }
  final today = DateTime.now().weekday - 1;
  if (planner.week == mondayOf(DateTime.now())) {
    for (final m in planner.meals.where((m) => m.day == today)) {
      final r = content.cached(m.recipeId);
      out.add((
        m.mealType == MealType.lunch ? Icons.wb_sunny_outlined : Icons.nightlight_outlined,
        context.tr('update_planned', {'meal': context.tr(m.mealType.name), 'dish': r?.localizedTitle(context.lang) ?? '…'}),
        () => Shell.goToTab(context, 1),
      ));
    }
  }
  final unrated = lib.history.where((h) => h.rating == null).length;
  if (unrated > 0) {
    out.add((Icons.rate_review_outlined, context.tr('update_review', {'n': unrated}), () => Shell.goToTab(context, 4)));
  }
  if (lib.requests.isNotEmpty) {
    out.add((Icons.how_to_vote_outlined, context.tr('update_requests', {'n': lib.requests.length}), () => Shell.goToTab(context, 4)));
  }
  return out;
}

Future<void> showUpdatesSheet(BuildContext context) => showModalBottomSheet(
      context: context,
      builder: (ctx) {
        final items = updates(context);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(ctx.tr('updates'), style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              if (items.isEmpty)
                Column(children: [
                  const IfeeIcon(pose: IfeePose.bowl, size: IfeeSize.medium),
                  Text(ctx.tr('all_caught_up'), style: Theme.of(ctx).textTheme.titleMedium),
                ])
              else
                for (final (icon, text, go) in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SoftCard(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      onTap: () {
                        Navigator.pop(ctx);
                        go();
                      },
                      child: Row(children: [
                        Icon(icon, color: Ds.blue),
                        const SizedBox(width: 12),
                        Expanded(child: Text(text)),
                        const Icon(Icons.chevron_right_rounded, color: Ds.grey),
                      ]),
                    ),
                  ),
            ]),
          ),
        );
      },
    );

/// Gradient header: grid + date, bookmark + bell, "Good morning, Ada", Ifee waving.
class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final auth = context.watch<AuthService>();
    context.watch<LibraryProvider>();
    context.watch<CookSessionProvider>();
    context.watch<PlannerProvider>();
    final now = DateTime.now();
    final name = auth.displayName.isNotEmpty ? auth.displayName.split(' ').first : context.tr('chef');
    final badge = updates(context).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconButton(
            tooltip: context.tr('all_countries_title', {'n': context.read<ContentProvider>().countries.length}),
            icon: const Icon(Icons.grid_view_rounded, size: 22),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AllCountriesScreen())),
          ),
          CapsLabel(formattedDate(context, now), color: t.colorScheme.onSurface.withValues(alpha: 0.7)),
          const Spacer(),
          IconButton(
            tooltip: context.tr('saved'),
            icon: const Icon(Icons.bookmark_border_rounded),
            onPressed: () => Shell.goToTab(context, 4),
          ),
          IconButton(
            tooltip: context.tr('updates'),
            onPressed: () => showUpdatesSheet(context),
            icon: Badge(
              isLabelVisible: badge > 0,
              backgroundColor: Ds.badgeRed,
              label: Text('$badge'),
              child: const Icon(Icons.notifications_none_rounded),
            ),
          ),
        ]),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                context.tr(greetingKey(now), {'name': name}),
                style: t.textTheme.headlineMedium?.copyWith(height: 1.15, fontSize: 30),
              ),
            ),
          ),
          const IfeeIcon(pose: IfeePose.waving, dimension: 118),
        ]),
      ]),
    );
  }
}

/// Big white hero card: COOKING SCORE (from your ratings) or the Signature recipe count.
class HeroScoreCard extends StatefulWidget {
  const HeroScoreCard({super.key});
  @override
  State<HeroScoreCard> createState() => _HeroScoreCardState();
}

class _HeroScoreCardState extends State<HeroScoreCard> {
  int? _count;

  @override
  void initState() {
    super.initState();
    context.read<ContentProvider>().signatureCount().then((n) {
      if (mounted) setState(() => _count = n);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final lib = context.watch<LibraryProvider>();
    final content = context.read<ContentProvider>();
    final rated = lib.history.where((h) => h.rating != null).toList();
    final score = rated.isEmpty
        ? null
        : rated.map((h) => switch (h.rating) { 'love' => 100.0, 'ok' => 70.0, _ => 30.0 }).reduce((a, b) => a + b) / rated.length;
    final mins = DateTime.now().difference(content.loadedAt).inMinutes;
    final countries = content.signatureCountries.length;
    final nf = NumberFormat.decimalPattern(context.lang == 'pcm' ? 'en' : context.lang);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: SoftCard(
        radius: Ds.rHero,
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CapsLabel(context.tr(score != null ? 'cooking_score' : 'signature_recipes_label')),
          const SizedBox(height: 6),
          Text(
            score != null ? '${score.toStringAsFixed(1)}%' : (_count == null ? '—' : nf.format(_count)),
            style: t.textTheme.displaySmall?.copyWith(fontSize: 46, fontWeight: FontWeight.w700, letterSpacing: -1),
          ),
          const SizedBox(height: 6),
          CapsLabel(
            [
              if (score != null) context.tr('based_on_n_rated', {'n': rated.length}),
              context.tr('n_verified_recipes', {'n': _count == null ? '…' : nf.format(_count), 'c': countries}),
              mins < 1 ? context.tr('updated_just_now') : context.tr('updated_n_min_ago', {'n': mins}),
            ].join(' • '),
            size: 10.5,
          ),
        ])),
          const SizedBox(width: 8),
          const IfeeIcon(pose: IfeePose.bowl, dimension: 92),
        ]),
      ),
    );
  }
}

/// "+ ASK IFOOD AI" (navy pill) + "SEARCH" (white pill).
class AskSearchRow extends StatelessWidget {
  const AskSearchRow({super.key});
  @override
  Widget build(BuildContext context) {
    Widget pill({required bool dark, required Widget icon, required String label, required VoidCallback onTap}) => Expanded(
          child: Container(
            height: 54,
            decoration: BoxDecoration(
              color: dark ? Ds.navy : Theme.of(context).colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(Ds.rPill),
              boxShadow: Ds.shadow(context),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(Ds.rPill),
              child: InkWell(
                borderRadius: BorderRadius.circular(Ds.rPill),
                onTap: onTap,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  icon,
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(label.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                          fontSize: 13,
                          color: dark ? Colors.white : Theme.of(context).colorScheme.onSurface,
                        )),
                  ),
                ]),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Row(children: [
        pill(
          dark: true,
          icon: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 18),
          label: '+ ${context.tr('ask_ifood_ai')}',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AiChatScreen())),
        ),
        const SizedBox(width: 12),
        pill(
          dark: false,
          icon: const Icon(Icons.search_rounded, size: 20),
          label: context.tr('search_label'),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen())),
        ),
      ]),
    );
  }
}

/// Tiny bar chart; the last bar is highlighted.
class MiniBars extends StatelessWidget {
  const MiniBars({super.key, required this.values, this.height = 34});
  final List<double> values;
  final double height;
  @override
  Widget build(BuildContext context) {
    final max = values.fold<double>(0, (a, b) => b > a ? b : a);
    return SizedBox(
      height: height,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Container(
                height: max == 0 ? 4 : (4 + (height - 4) * values[i] / max),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: i == values.length - 1 ? Ds.blueGradient : null,
                  color: i == values.length - 1 ? null : Ds.sky.withValues(alpha: 0.55),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// DISHES COOKED + COUNTRIES COOKED cards (real data from your cooking history).
class StatsRow extends StatelessWidget {
  const StatsRow({super.key, this.padding = const EdgeInsets.fromLTRB(20, 14, 20, 0)});
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final lib = context.watch<LibraryProvider>();
    final total = context.read<ContentProvider>().countries.length;
    final now = DateTime.now();
    final day0 = DateTime(now.year, now.month, now.day);
    final perDay = [
      for (var i = 6; i >= 0; i--)
        lib.history.where((h) {
          final d = DateTime(h.startTime.year, h.startTime.month, h.startTime.day);
          return d == day0.subtract(Duration(days: i));
        }).length.toDouble(),
    ];
    final thisWeek = perDay.fold<double>(0, (a, b) => a + b).round();
    final perWeek = [
      for (var w = 6; w >= 0; w--)
        lib.history
            .where((h) => h.startTime.isBefore(day0.add(const Duration(days: 1)).subtract(Duration(days: 7 * w))))
            .map((h) => h.countryId)
            .toSet()
            .length
            .toDouble(),
    ];
    Widget card(String label, List<double> bars, String value, String foot) => Expanded(
          child: SoftCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CapsLabel(label, size: 10.5),
              const SizedBox(height: 10),
              MiniBars(values: bars),
              const SizedBox(height: 10),
              Text(value, style: t.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
              CapsLabel(foot, size: 10, color: Ds.blue),
            ]),
          ),
        );
    return Padding(
      padding: padding,
      child: Row(children: [
        card(context.tr('stat_dishes_cooked'), perDay, '${lib.dishesCooked}', context.tr('plus_n_this_week', {'n': thisWeek})),
        const SizedBox(width: 12),
        card(context.tr('stat_countries_cooked'), perWeek, '${lib.countriesCooked.length}',
            context.tr('of_n_countries', {'n': total})),
      ]),
    );
  }
}

/// "Continue cooking": live session + recent dishes (or picks for you when new).
class ContinueCooking extends StatefulWidget {
  const ContinueCooking({super.key});
  @override
  State<ContinueCooking> createState() => _ContinueCookingState();
}

class _ContinueCookingState extends State<ContinueCooking> {
  List<Recipe> _items = const [];
  String _key = '';

  Future<void> _load() async {
    final content = context.read<ContentProvider>();
    final lib = context.read<LibraryProvider>();
    final session = context.read<CookSessionProvider>();
    final taste = context.read<TasteProvider>();
    final ids = <String>[
      if (session.active && session.recipe != null) session.recipe!.id,
      for (final h in lib.history) h.recipeId,
    ];
    var items = await content.recipes(ids.toSet().take(10).toList());
    if (items.isEmpty) {
      final all = [...await content.allRecipes()]..sort((a, b) => taste.score(b).compareTo(taste.score(a)));
      items = all.take(8).toList();
    }
    if (mounted) setState(() => _items = items);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final lib = context.watch<LibraryProvider>();
    final session = context.watch<CookSessionProvider>();
    final key = '${lib.history.length}|${session.recipe?.id}|${session.active}';
    if (key != _key) {
      _key = key;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    final started = session.active || lib.history.isNotEmpty;
    final ml = MaterialLocalizations.of(context);
    String meta(Recipe r) {
      if (session.active && session.recipe?.id == r.id) {
        return context.tr('step_x_of_y', {'x': session.stepIndex + 1, 'y': r.steps.length});
      }
      final h = lib.history.where((h) => h.recipeId == r.id).firstOrNull;
      if (h != null) return context.tr('cooked_on', {'date': ml.formatShortMonthDay(h.startTime)});
      return timeLabel(context, r.totalMin);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 12, 10),
        child: Row(children: [
          Expanded(child: Text(context.tr(started ? 'continue_cooking' : 'start_cooking'), style: t.textTheme.titleLarge)),
          TextButton(onPressed: () => Shell.goToTab(context, 2), child: CapsLabel(context.tr('view_all'), color: Ds.blue)),
        ]),
      ),
      SizedBox(
        height: 214,
        child: _items.isEmpty
            ? const Center(child: IfeeLoading(size: IfeeSize.small))
            : ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                itemCount: _items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (ctx, i) {
                  final r = _items[i];
                  final live = session.active && session.recipe?.id == r.id;
                  final country = context.read<ContentProvider>().country(r.countryId);
                  return SizedBox(
                    width: 168,
                    child: SoftCard(
                      padding: const EdgeInsets.all(8),
                      onTap: () => live
                          ? Navigator.push(context, MaterialPageRoute(builder: (_) => const CookModeScreen()))
                          : openRecipe(context, r),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Stack(children: [
                          FoodImage(recipe: r, height: 112, width: 152, radius: 14, emojiSize: 44),
                          if (live)
                            Positioned(
                              left: 6,
                              top: 6,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(color: Ds.blue, borderRadius: BorderRadius.circular(20)),
                                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 16),
                              ),
                            ),
                        ]),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(r.localizedTitle(context.lang),
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
                            const SizedBox(height: 2),
                            CapsLabel('${country?.flagEmoji ?? ''} ${meta(r)}', size: 10),
                          ]),
                        ),
                      ]),
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}
