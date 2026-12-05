import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../core/units.dart';
import '../models/country.dart';
import '../models/pantry.dart';
import '../models/recipe.dart';
import '../services/dish_facts.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/nutrition_service.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/settings_provider.dart';
import '../widgets/food_image.dart';
import '../widgets/nutrition_bars.dart';
import '../widgets/recipe_card.dart';
import '../widgets/sheets.dart';
import '../widgets/video_player.dart';
import 'allergy_screen.dart';
import 'fridge_screen.dart' show FridgeBanner;
import 'store_screens.dart' show WhereToBuySection;
import '../models/taste_dna.dart';
import '../state/v23_providers.dart';
import '../widgets/adaptive_widgets.dart';
import 'cook_mode_screen.dart';
import 'login_screen.dart';

const kSwapLocations = [('uk', '🇬🇧'), ('us', '🇺🇸'), ('ng', '🇳🇬'), ('gh', '🇬🇭')];
const _locCountry = {'ng': 'nigeria', 'gh': 'ghana', 'uk': 'uk'};

/// Resolved swap for one ingredient at a location (null = use the original).
PantrySwap? activeSwap(Ingredient ing, Map<String, PantryItem> pantry, String location) {
  final p = ing.pantryId == null ? null : pantry[ing.pantryId];
  if (p == null) return null;
  if (_locCountry[location] == p.originCountry) return null;
  final s = p.swapFor(location);
  if (s == null || s.isOriginal) return null;
  return s;
}

class RecipeDetailScreen extends StatefulWidget {
  const RecipeDetailScreen({super.key, required this.recipeId, this.initial});
  final String recipeId;
  final Recipe? initial;

  @override
  State<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends State<RecipeDetailScreen> {
  Recipe? _r;
  int? _servings;
  MeasurementSystem? _units;
  bool? _swapOn;
  String? _swapLoc;
  String? _readLang;
  Map<String, PantryItem> _pantry = const {};
  List<Recipe> _related = const [];
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    _r = widget.initial;
    _load();
    context.read<AnalyticsService>().recipeViewed(widget.recipeId);
  }

  Future<void> _load() async {
    final content = context.read<ContentProvider>();
    final r = await content.recipe(widget.recipeId) ?? widget.initial;
    if (r == null) {
      if (mounted) setState(() => _missing = true);
      return;
    }
    final pantry = await content.pantryFor(r);
    final related = await content.recipes(r.relatedRecipeIds);
    if (!mounted) return;
    setState(() {
      _r = r;
      _pantry = pantry;
      _related = related;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_missing) {
      return Scaffold(appBar: AppBar(), body: Center(child: Text(context.tr('recipe_not_found'))));
    }
    final base = _r;
    if (base == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    // Adaptive Cook: show "Your Version" (Taste DNA) unless the cook picked Original.
    final dnaP = context.watch<TasteDnaProvider>();
    final mine = base.isDrink ? base : personalise(base, dnaP.dna, insight: dnaP.insight(base.id));
    final diff = personalDiff(base, mine);
    final r = dnaP.yourVersion ? mine : base;
    final t = Theme.of(context);
    final content = context.watch<ContentProvider>();
    final settings = context.watch<SettingsProvider>();
    final lib = context.watch<LibraryProvider>();
    final country = content.country(r.countryId);
    final lang = _readLang ?? context.lang;
    final servings = _servings ?? r.servings;
    final units = _units ??
        (settings.measurementOverride == null ? null : MeasurementSystem.values.byName(settings.measurementOverride!)) ??
        country?.measurementDefault ??
        MeasurementSystem.grams;
    final swapOn = _swapOn ?? settings.autoSwap;
    final swapLoc = _swapLoc ?? settings.swapLocation;
    final perServing = context.read<NutritionCalculator>().perServing(r);
    final hasSwaps = r.ingredients.any((i) => i.pantryId != null && _pantry.containsKey(i.pantryId));

    return Scaffold(
      body: CustomScrollView(slivers: [
        // Full-width photo with back / share and the SAVE (black) / SAVED (red) pill.
        SliverAppBar(
          pinned: true,
          expandedHeight: 400,
          backgroundColor: Ds.cream,
          leading: Padding(
            padding: const EdgeInsets.all(6),
            child: CircleAvatar(
              backgroundColor: Colors.white.withValues(alpha: 0.9),
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                icon: const Icon(Icons.arrow_back_rounded, color: Ds.ink),
                onPressed: () => Navigator.maybePop(context),
              ),
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: CircleAvatar(
                backgroundColor: Colors.white.withValues(alpha: 0.9),
                child: IconButton(
                  tooltip: context.tr('share'),
                  icon: const Icon(Icons.ios_share_rounded, color: Ds.ink),
                  onPressed: () => SharePlus.instance.share(ShareParams(
                    text: context.tr('share_recipe_text', {'dish': r.localizedTitle(lang), 'country': country?.name ?? ''}),
                  )),
                ),
              ),
            ),
          ],
          flexibleSpace: FlexibleSpaceBar(
            background: Stack(fit: StackFit.expand, children: [
              FoodImage(recipe: r, radius: 0, emojiSize: 120),
              if (r.imageCredit.isNotEmpty)
                Positioned(
                  left: 12,
                  bottom: 12,
                  right: 170,
                  child: GestureDetector(
                    onTap: r.imageSource.isEmpty ? null : () => launchUrl(Uri.parse(r.imageSource), mode: LaunchMode.externalApplication),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(8)),
                      child: Text('📷 ${r.imageCredit}',
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 10.5)),
                    ),
                  ),
                ),
              Positioned(
                right: 18,
                bottom: 18,
                child: Material(
                  color: lib.isSaved(r.id) ? Ds.red : Ds.ink,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => _save(context, r.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(lib.isSaved(r.id) ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, color: Colors.white, size: 20),
                        const SizedBox(width: 10),
                        Text(context.tr(lib.isSaved(r.id) ? 'saved' : 'save').toUpperCase(),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
        // Serif title · "author" line (country) · YIELD / TIME · description · tag pill · ingredients preview.
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.localizedTitle(lang), style: Ds.serif(30, height: 1.15)),
              const SizedBox(height: 10),
              Text(
                [
                  if (country != null) '${country.flagEmoji} ${country.localizedName(context.lang)}',
                  if (r.isSignature) context.tr('badge_signature'),
                ].join(' · ').toUpperCase(),
                style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1.6, fontSize: 14),
              ),
              const SizedBox(height: 18),
              Row(children: [
                _Meta(context.tr('yield').toUpperCase(), context.tr('n_servings', {'n': r.servings})),
                const SizedBox(width: 36),
                _Meta(context.tr('time').toUpperCase(), timeLabel(context, r.totalMin)),
              ]),
              if ((r.description.isNotEmpty ? r.description : r.story).isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(r.description.isNotEmpty ? r.description : r.story,
                    maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Ds.grey, fontSize: 17, height: 1.55)),
              ],
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _Tag(context.tr(DishTab.of(r).l10nKey)),
                if (r.isDrink) _Tag(r.isHot ? context.tr('hot') : context.tr('cold')),
                if (r.isDrink && r.isAlcoholFree) _Tag(context.tr('alcohol_free')),
              ]),
              CooksSay(recipeId: r.id),
              if (!r.isDrink) YourVersionToggle(diff: diff),
              FridgeBanner(recipe: r),
              const SizedBox(height: 22),
              Text(context.tr('ingredients_preview'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              for (final i in r.ingredients.take(5))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text.rich(TextSpan(children: [
                    if (i.unit != 'to taste')
                      TextSpan(
                        text: '${formatNumber(i.amount * servings / r.servings)}${i.unit == 'piece' ? '' : ' ${i.unit}'}  ',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    TextSpan(text: i.localizedName(lang)),
                    if (i.unit == 'to taste') TextSpan(text: ', ${context.tr('to_taste')}'),
                  ]), style: const TextStyle(fontSize: 16)),
                ),
              if (r.ingredients.length > 5)
                Text(context.tr('n_more_in_cook_mode', {'n': r.ingredients.length - 5}), style: const TextStyle(color: Ds.grey, fontSize: 14)),
            ]),
          ),
        ),
        // Video directly below the hero image. Hidden entirely when there is none.
        SliverToBoxAdapter(child: VideoSection(recipe: r)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 10, runSpacing: 10, children: [
                _Fact(Icons.signal_cellular_alt_rounded, context.tr(difficultyKey(r))),
                _Fact(Icons.savings_outlined, context.tr(isBudget(r, settings.location) ? 'cost_budget' : 'cost_medium')),
                _Fact(Icons.verified_outlined, context.tr('taste_trust_n', {'n': tasteTrustScore(r)}),
                    onTap: () => showDialog(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text(ctx.tr('taste_trust_title')),
                            content: Text(ctx.tr('taste_trust_explain')),
                            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('ok')))],
                          ),
                        )),
                _Fact(Icons.timer_outlined, context.tr('prep_n', {'n': timeLabel(context, r.prepMin)})),
                _Fact(Icons.local_fire_department_outlined, context.tr('cook_n', {'n': timeLabel(context, r.cookMin)})),
                if (r.spiceLevel > 0) _Fact(Icons.whatshot_rounded, '🌶️' * r.spiceLevel.clamp(1, 5)),
              ]),
              if (allergyTags(r).isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(context.tr('contains_allergens'), style: t.textTheme.titleSmall),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final a in allergyTags(r))
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: const Color(0xFFFFF4E5), borderRadius: BorderRadius.circular(20)),
                      child: Text('${a.emoji} ${context.tr(a.l10nKey)}', style: const TextStyle(fontSize: 12.5)),
                    ),
                ]),
              ],
              const SizedBox(height: 16),
              // Cook This · Allergy Check · Save
              FilledButton.icon(
                onPressed: () => startCooking(context, base),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(context.tr(r.isSignature ? 'cook_this_signature' : 'cook_this')),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => openAllergyCheck(context, recipe: r),
                    icon: const Icon(Icons.health_and_safety_outlined),
                    label: Text(context.tr('allergy_check')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _save(context, r.id),
                    icon: Icon(lib.isSaved(r.id) ? Icons.favorite_rounded : Icons.favorite_border_rounded),
                    label: Text(context.tr(lib.isSaved(r.id) ? 'saved' : 'save')),
                  ),
                ),
              ]),
              const SizedBox(height: 4),
              Center(
                child: TextButton.icon(
                  onPressed: () async {
                    if (await requireLogin(context, 'login_reason_plan') && context.mounted) showAddToPlanSheet(context, r);
                  },
                  icon: const Icon(Icons.event_available_rounded),
                  label: Text(context.tr('add_to_plan')),
                ),
              ),
            ]),
          ),
        ),
        // Story + verification
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('the_story'), style: t.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(r.story.isNotEmpty ? r.story : r.description, style: t.textTheme.bodyLarge?.copyWith(height: 1.5)),
              if (lang != 'en' && r.storySummary(lang) != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: t.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(14)),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.translate_rounded, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(r.storySummary(lang)!, style: t.textTheme.bodyMedium)),
                  ]),
                ),
              ],
              const SizedBox(height: 12),
              _VerifiedBadge(recipe: r, country: country),
            ]),
          ),
        ),
        // Language toggle for this recipe only.
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('read_recipe_in'), style: t.textTheme.titleSmall),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final l in kLanguages)
                  ChoiceChip(
                    label: Text(l.nativeName),
                    selected: lang == l.code,
                    onSelected: (_) => setState(() => _readLang = l.code),
                  ),
              ]),
              if (!r.isSignature && lang != 'en')
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(context.tr('translation_pending'), style: t.textTheme.bodySmall),
                ),
            ]),
          ),
        ),
        // Ingredients
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(context.tr('ingredients'), style: t.textTheme.titleLarge)),
                _ServingsStepper(
                  value: servings,
                  onChanged: (v) => setState(() => _servings = v),
                ),
              ]),
              const SizedBox(height: 10),
              SegmentedButton<MeasurementSystem>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: MeasurementSystem.cups, label: Text(context.tr('units_cups'))),
                  ButtonSegment(value: MeasurementSystem.grams, label: Text(context.tr('units_grams'))),
                  ButtonSegment(value: MeasurementSystem.gramsSpoons, label: Text(context.tr('units_spoons'))),
                ],
                selected: {units},
                onSelectionChanged: (v) => setState(() => _units = v.first),
              ),
              if (hasSwaps) ...[
                const SizedBox(height: 12),
                Card(
                  color: t.brightness == Brightness.dark ? t.colorScheme.surfaceContainer : Ds.mint,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 8, 10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: swapOn,
                        onChanged: (v) => setState(() => _swapOn = v),
                        title: Text(context.tr('pantry_swap_toggle', {'place': context.tr('loc_short_$swapLoc')}),
                            style: t.textTheme.titleSmall),
                        subtitle: Text(context.tr('pantry_swap_sub')),
                      ),
                      Wrap(spacing: 8, children: [
                        for (final (code, flag) in kSwapLocations)
                          ChoiceChip(
                            label: Text('$flag ${context.tr('loc_short_$code')}'),
                            selected: swapLoc == code,
                            onSelected: (_) => setState(() {
                              _swapLoc = code;
                              _swapOn = true;
                            }),
                          ),
                      ]),
                    ]),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              for (final ing in r.ingredients)
                _IngredientRow(
                  ing: ing,
                  scale: servings / r.servings,
                  units: units,
                  lang: lang,
                  swap: swapOn ? activeSwap(ing, _pantry, swapLoc) : null,
                  original: swapOn && ing.pantryId != null ? _pantry[ing.pantryId] : null,
                  location: swapLoc,
                ),
              WhereToBuySection(recipe: r),
            ]),
          ),
        ),
        // Steps
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('method'), style: t.textTheme.titleLarge),
              const SizedBox(height: 8),
              for (final s in r.steps) _StepRow(step: s, lang: lang),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('nutrition'), style: t.textTheme.titleLarge),
              const SizedBox(height: 10),
              NutritionPanel(perServing: perServing, servings: servings),
              if (!r.hasVideo) ...[
                const SizedBox(height: 14),
                TextButton.icon(
                  onPressed: () => _suggestVideo(context, r),
                  icon: const Icon(Icons.video_call_outlined),
                  label: Text(context.tr('suggest_a_video')),
                ),
              ],
            ]),
          ),
        ),
        if (_related.isNotEmpty) ...[
          SliverToBoxAdapter(child: SectionHeader(context.tr('you_might_also_like'))),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 236,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: _related.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (ctx, i) => RecipeCard(recipe: _related[i], width: 180, imageHeight: 140),
              ),
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 110)),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              minimumSize: const Size.fromHeight(58),
              side: const BorderSide(color: Ds.ink, width: 1.6),
            ),
            onPressed: () => startCooking(context, base),
            child: Text(context.tr('start_cooking').toUpperCase(),
                style: const TextStyle(letterSpacing: 2, fontWeight: FontWeight.w700, fontSize: 15, color: Ds.ink)),
          ),
        ),
      ),
    );
  }

  Future<void> _save(BuildContext context, String id) async {
    final lib = context.read<LibraryProvider>();
    if (lib.isSaved(id) || await requireLogin(context, 'login_reason_save')) lib.toggleSaved(id);
  }

  Future<void> _suggestVideo(BuildContext context, Recipe r) async {
    final ctrl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('suggest_a_video')),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://www.youtube.com/watch?v=…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(ctx.tr('send'))),
        ],
      ),
    );
    if (url == null || !context.mounted) return;
    final valid = RegExp(r'(youtube\.com/watch\?v=|youtu\.be/|youtube\.com/shorts/)[\w-]{11}').hasMatch(url);
    if (!valid) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('invalid_youtube_link'))));
      return;
    }
    await context
        .read<ContentProvider>()
        .repo
        .suggestVideo(recipeId: r.id, youtubeUrl: url, userId: context.read<AuthService>().uid);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('video_suggested'))));
    }
  }
}


class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text, {this.onTap});
  final IconData icon;
  final String text;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final box = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.colorScheme.outlineVariant),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: t.colorScheme.primary),
        const SizedBox(width: 6),
        Text(text, style: t.textTheme.labelLarge),
        if (onTap != null) ...[const SizedBox(width: 4), Icon(Icons.info_outline_rounded, size: 14, color: t.colorScheme.primary)],
      ]),
    );
    return onTap == null ? box : InkWell(borderRadius: BorderRadius.circular(14), onTap: onTap, child: box);
  }
}

class _VerifiedBadge extends StatelessWidget {
  const _VerifiedBadge({required this.recipe, required this.country});
  final Recipe recipe;
  final Country? country;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final v = recipe.verifiedBy;
    final text = v != null
        ? context.tr('verified_by', {'name': v.name, 'from': v.from})
        : context.tr('verification_pending', {'country': country?.localizedName(context.lang) ?? ''});
    return Row(children: [
      Icon(v != null ? Icons.verified_rounded : Icons.pending_outlined,
          size: 20, color: v != null ? t.colorScheme.primary : t.colorScheme.onSurfaceVariant),
      const SizedBox(width: 6),
      Expanded(child: Text(text, style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
    ]);
  }
}

class _ServingsStepper extends StatelessWidget {
  const _ServingsStepper({required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: t.colorScheme.outlineVariant),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: context.tr('fewer_servings'),
          onPressed: value > 1 ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove_rounded),
        ),
        Text(context.tr('servings_n', {'n': value}), style: t.textTheme.titleSmall),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: context.tr('more_servings'),
          onPressed: value < 30 ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add_rounded),
        ),
      ]),
    );
  }
}

class _IngredientRow extends StatelessWidget {
  const _IngredientRow({
    required this.ing,
    required this.scale,
    required this.units,
    required this.lang,
    required this.swap,
    required this.original,
    required this.location,
  });
  final Ingredient ing;
  final double scale;
  final MeasurementSystem units;
  final String lang;
  final PantrySwap? swap;
  final PantryItem? original;
  final String location;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final (amount, alt) = formatIngredientAmount(ing, scale, units);
    final name = ing.localizedName(lang);
    final showBoth = lang != 'en' && name != ing.name;
    final originalHere = original != null && swap == null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 96,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(amount == 'to taste' ? context.tr('to_taste') : amount,
                style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.primary)),
            if (alt != null) Text(alt, style: t.textTheme.bodySmall),
          ]),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (swap == null)
              Text(showBoth ? '$name (${ing.name})' : name, style: t.textTheme.bodyLarge)
            else ...[
              Text(swap!.swapName, style: t.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
              Text(context.tr('swap_instead_of', {'name': showBoth ? '$name (${ing.name})' : name}),
                  style: t.textTheme.bodySmall?.copyWith(decoration: TextDecoration.lineThrough)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                _AuthChip(swap!.authenticity),
                Text('${swap!.shop} · ${swap!.aisle} · ${formatMoney(swap!.price, location)}',
                    style: t.textTheme.bodySmall),
              ]),
              if (swap!.note.isNotEmpty)
                Text('💡 ${swap!.note}', style: t.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
            ],
            if (originalHere && original!.swapFor(location)?.isOriginal == true)
              Text(context.tr('original_available', {'shop': original!.swapFor(location)!.shop}),
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.primary)),
            if (ing.optional) Text(context.tr('optional'), style: t.textTheme.bodySmall),
          ]),
        ),
      ]),
    );
  }
}

class _AuthChip extends StatelessWidget {
  const _AuthChip(this.pct);
  final int pct;
  @override
  Widget build(BuildContext context) {
    final c = pct >= 85 ? const Color(0xFF2E7D32) : (pct >= 70 ? const Color(0xFFE09B1A) : const Color(0xFFC0532B));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
      child: Text(context.tr('authenticity_pct', {'n': pct}),
          style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.lang});
  final RecipeStep step;
  final String lang;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tip = step.tipText(lang);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CircleAvatar(
          radius: 15,
          backgroundColor: t.colorScheme.primary,
          child: Text('${step.order}', style: TextStyle(color: t.colorScheme.onPrimary, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(step.text(lang), style: t.textTheme.bodyLarge?.copyWith(height: 1.45)),
            if (step.timerSec > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  Icon(Icons.timer_rounded, size: 16, color: t.colorScheme.primary),
                  const SizedBox(width: 4),
                  Text(formatDuration(step.timerSec),
                      style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary)),
                ]),
              ),
            if (tip.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('💡 $tip', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ),
            if (step.imageUrl.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(kRadius),
                  child: Image.network(step.imageUrl, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: Ds.grey, fontSize: 13, letterSpacing: 1.4, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      ]);
}

/// Pale green tag pill ("Dessert").
class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        decoration: BoxDecoration(color: Ds.sage, borderRadius: BorderRadius.circular(30)),
        child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      );
}
