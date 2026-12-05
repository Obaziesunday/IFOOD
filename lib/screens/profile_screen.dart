import '../state/v23_providers.dart';
import 'taste_passport_screen.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/plan.dart';
import '../widgets/ifee_icon.dart';
import 'home_widgets.dart' show StatsRow;
import '../core/units.dart';
import '../models/recipe.dart';
import '../services/auth_service.dart';
import '../services/shopping_service.dart' show priceLocation;
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/settings_provider.dart';
import '../state/taste_provider.dart';
import '../widgets/recipe_card.dart';
import '../state/allergy_provider.dart';
import 'allergy_screen.dart';
import 'budget_screen.dart';
import 'language_settings_screen.dart';
import 'login_screen.dart';
import 'onboarding_screen.dart' show kLocations;
import 'pantry_search_screen.dart';
import 'splash_screen.dart';

/// Screen 20 — User Profile: photo, name, location, language, taste profile, stats,
/// Taste Passport, saved, history, pantry, budget, requests, settings, log out.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _videoOnly = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SafeArea(
      bottom: false,
      child: DefaultTabController(
        length: 7,
        child: NestedScrollView(
          headerSliverBuilder: (ctx, _) => [
            const SliverToBoxAdapter(child: _Header()),
            const SliverToBoxAdapter(child: _ReviewBanner()),
            const SliverToBoxAdapter(child: StatsRow(padding: EdgeInsets.fromLTRB(16, 8, 16, 0))),
            const SliverToBoxAdapter(child: _Stats()),
            const SliverToBoxAdapter(child: _Passport()),
            SliverToBoxAdapter(
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelStyle: t.textTheme.titleSmall,
                tabs: [
                  Tab(text: context.tr('saved')),
                  Tab(text: context.tr('cooked_history')),
                  Tab(text: context.tr('my_pantry')),
                  Tab(text: context.tr('my_budget')),
                  Tab(text: context.tr('my_requests')),
                  Tab(text: context.tr('my_allergies')),
                  Tab(text: context.tr('settings')),
                ],
              ),
            ),
          ],
          body: TabBarView(children: [
            _SavedTab(videoOnly: _videoOnly, onVideoOnly: (v) => setState(() => _videoOnly = v)),
            const _HistoryTab(),
            const _PantryTab(),
            const _BudgetTab(),
            const _RequestsTab(),
            const _AllergiesTab(),
            const _SettingsTab(),
          ]),
        ),
      ),
    );
  }
}

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, this.radius = 34});
  final double radius;
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final t = Theme.of(context);
    final photo = auth.photoBytes;
    return CircleAvatar(
      radius: radius,
      backgroundColor: photo == null ? Ds.peach : t.colorScheme.primary,
      backgroundImage: photo == null ? null : MemoryImage(photo),
      // No uploaded photo: the default chef (Ifee), never a letter or grey placeholder.
      child: photo != null ? null : ClipOval(child: IfeeIcon(faceOnly: true, dimension: radius * 2)),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final auth = context.watch<AuthService>();
    final s = context.watch<SettingsProvider>();
    final taste = context.watch<TasteProvider>();
    final content = context.read<ContentProvider>();
    final sum = taste.summary();
    final top = content.country(sum.topCountry);
    final loc = kLocations.firstWhere((l) => l.$1 == s.location);
    final lang = languageFor(s.lang);
    final parts = <String>[
      if (top != null && sum.topTag != null)
        context.tr('taste_you_love_tag_country', {'tag': context.tr('tag_${sum.topTag}'), 'adjective': top.adjective})
      else if (top != null)
        context.tr('taste_you_love_country', {'adjective': top.adjective}),
      if (sum.dislikedTag != null) context.tr('taste_you_dislike', {'tag': context.tr('tag_${sum.dislikedTag}')}),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const ProfileAvatar(),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(auth.displayName.isNotEmpty ? auth.displayName : context.tr('guest_cook'), style: t.textTheme.titleLarge),
              Text('${loc.$2} ${context.tr(loc.$3)} · ${lang.flag} ${lang.nativeName}', style: t.textTheme.bodySmall),
              Text(
                auth.isSignedIn
                    ? (auth.email.isNotEmpty ? auth.email : context.tr('signed_in'))
                    : context.tr('guest_browsing'),
                style: t.textTheme.bodySmall,
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          if (auth.isSignedIn)
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => showEditProfile(context),
                icon: const Icon(Icons.edit_outlined),
                label: Text(context.tr('edit_profile')),
              ),
            )
          else
            Expanded(
              child: FilledButton(
                onPressed: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const LoginScreen(returnAfter: true))),
                child: Text(context.tr('log_in_or_sign_up')),
              ),
            ),
        ]),
        if (parts.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.brightness == Brightness.dark ? t.colorScheme.surfaceContainer : Ds.mint,
              borderRadius: BorderRadius.circular(Ds.rCard),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('taste_profile'), style: t.textTheme.labelLarge),
              const SizedBox(height: 2),
              Text('👅 ${parts.join(' · ')}', style: t.textTheme.bodyMedium),
            ]),
          ),
        ],
      ]),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats();
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final lib = context.watch<LibraryProvider>();
    final loc = priceLocation(context.watch<SettingsProvider>().location);
    final saved = lib.moneySaved;
    final savedLabel = saved.isEmpty
        ? formatMoney(0, loc)
        : (saved.containsKey(loc) ? formatMoney(saved[loc]!, loc) : saved.entries.map((e) => formatMoney(e.value, e.key)).join(' + '));
    Widget tile(String value, String label, IconData icon) => Expanded(
          child: SoftCard(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: Ds.blue.withValues(alpha: 0.1), shape: BoxShape.circle),
                child: Icon(icon, color: Ds.blue, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: t.textTheme.titleLarge)),
                  CapsLabel(label, size: 9.5),
                ]),
              ),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(children: [
        tile(savedLabel, context.tr('stat_money_saved'), Icons.savings_outlined),
        const SizedBox(width: 12),
        tile('${lib.dishesRescued}', context.tr('stat_dishes_rescued'), Icons.health_and_safety_outlined),
      ]),
    );
  }
}

/// Light-blue banner: cooked dishes that still need your review (rating).
class _ReviewBanner extends StatelessWidget {
  const _ReviewBanner();
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final pending = lib.history.where((h) => h.rating == null).toList();
    if (pending.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SoftCard(
        color: Ds.mint,
        onTap: () => _rate(context, pending.first),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          const Icon(Icons.rate_review_rounded, color: Ds.blue),
          const SizedBox(width: 10),
          Expanded(
            child: Text(context.tr('n_need_review', {'n': pending.length}),
                style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Ds.navy)),
          ),
          CapsLabel(context.tr('review_now'), color: Ds.blue),
        ]),
      ),
    );
  }

  Future<void> _rate(BuildContext context, CookSessionRecord rec) async {
    final rating = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(ctx.tr('did_you_like_dish', {'dish': rec.recipeTitle}), textAlign: TextAlign.center, style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 14),
            Row(children: [
              for (final (k, e) in [('love', '😍'), ('ok', '🙂'), ('no', '😕')])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: OutlinedButton(onPressed: () => Navigator.pop(ctx, k), child: Text('$e ${ctx.tr('rating_$k')}')),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
    if (rating == null || !context.mounted) return;
    final lib = context.read<LibraryProvider>();
    lib.addHistory(rec..rating = rating);
    final r = await context.read<ContentProvider>().recipe(rec.recipeId);
    if (r != null && context.mounted) context.read<TasteProvider>().recordCook(r, rating: rating);
  }
}

/// Taste Passport — a stamp for every country cooked.
class _Passport extends StatelessWidget {
  const _Passport();
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final lib = context.watch<LibraryProvider>();
    final content = context.read<ContentProvider>();
    final stamps = lib.passport.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    final ml = MaterialLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('🛂 ${context.tr('taste_passport')}', style: t.textTheme.titleMedium),
          const Spacer(),
          Text(context.tr('passport_count', {'n': stamps.length, 'total': content.countries.length}), style: t.textTheme.bodySmall),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TastePassportScreen())),
              icon: const Icon(Icons.badge_rounded, size: 18),
              label: Text(context.tr('tp_title'), overflow: TextOverflow.ellipsis),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FamilyRecipesScreen())),
              icon: const Icon(Icons.mic_rounded, size: 18),
              label: Text(context.tr('gm_grandma_recipes_n', {'n': context.watch<FamilyProvider>().all.length}), overflow: TextOverflow.ellipsis),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: 92,
          child: stamps.isEmpty
              ? Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border.all(color: t.colorScheme.outlineVariant, style: BorderStyle.solid),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(context.tr('passport_empty'), textAlign: TextAlign.center, style: t.textTheme.bodySmall),
                )
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: stamps.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (ctx, i) {
                    final c = content.country(stamps[i].key);
                    return Transform.rotate(
                      angle: (i.isEven ? -1 : 1) * 0.06,
                      child: Container(
                        width: 84,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: c?.primaryColor ?? t.colorScheme.primary, width: 3),
                        ),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text(c?.flagEmoji ?? '🌍', style: const TextStyle(fontSize: 26)),
                          Text(c?.localizedName(context.lang) ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: t.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                          Text(ml.formatShortMonthDay(stamps[i].value), style: t.textTheme.labelSmall?.copyWith(fontSize: 9)),
                        ]),
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

Future<void> showEditProfile(BuildContext context) async {
  final auth = context.read<AuthService>();
  final s = context.read<SettingsProvider>();
  final name = TextEditingController(text: auth.displayName);
  var location = s.location;
  var lang = s.lang;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(ctx.tr('edit_profile'), style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 14),
            Center(
              child: Stack(children: [
                const ProfileAvatar(radius: 44),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: IconButton.filled(
                    tooltip: ctx.tr('change_photo'),
                    onPressed: () async {
                      try {
                        final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 320, imageQuality: 80);
                        if (x != null) auth.updateProfile(photoBase64: base64Encode(await x.readAsBytes()));
                      } catch (_) {}
                    },
                    icon: const Icon(Icons.photo_camera_rounded, size: 18),
                  ),
                ),
              ]),
            ),
            if (auth.photoBase64 != null)
              TextButton(onPressed: () => auth.updateProfile(removePhoto: true), child: Text(ctx.tr('remove_photo'))),
            const SizedBox(height: 12),
            TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: ctx.tr('your_name')),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: location,
              decoration: InputDecoration(labelText: ctx.tr('where_i_live')),
              items: [for (final (c, f, k) in kLocations) DropdownMenuItem(value: c, child: Text('$f ${ctx.tr(k)}'))],
              onChanged: (v) => set(() => location = v ?? location),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: lang,
              decoration: InputDecoration(labelText: ctx.tr('language')),
              items: [for (final l in kLanguages) DropdownMenuItem(value: l.code, child: Text('${l.flag} ${l.nativeName}'))],
              onChanged: (v) => set(() => lang = v ?? lang),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () {
                auth.updateProfile(name: name.text);
                s.setLocation(location);
                s.setLang(lang);
                auth.syncPreferences(location: location, lang: lang);
                Navigator.pop(ctx);
              },
              child: Text(ctx.tr('save_changes')),
            ),
          ]),
        ),
      ),
    ),
  );
}

class _SavedTab extends StatelessWidget {
  const _SavedTab({required this.videoOnly, required this.onVideoOnly});
  final bool videoOnly;
  final ValueChanged<bool> onVideoOnly;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final ids = lib.saved;
    return FutureBuilder<List<Recipe>>(
      key: ValueKey(ids.join(',')),
      future: context.read<ContentProvider>().recipes(ids),
      builder: (ctx, snap) {
        final all = snap.data ?? const <Recipe>[];
        final list = videoOnly ? all.where((r) => r.hasVideo).toList() : all;
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 30), children: [
          Row(children: [
            FilterChip(
              avatar: const Icon(Icons.play_circle_outline_rounded, size: 18),
              label: Text(context.tr('with_video_only')),
              selected: videoOnly,
              onSelected: onVideoOnly,
            ),
            const Spacer(),
            Text(context.tr('n_saved', {'n': all.length})),
          ]),
          const SizedBox(height: 10),
          if (snap.connectionState == ConnectionState.done && list.isEmpty)
            _Empty(emoji: '💛', text: context.tr(videoOnly && all.isNotEmpty ? 'no_saved_with_video' : 'no_saved')),
          for (final r in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: RecipeTile(
                recipe: r,
                trailing: IconButton(
                  tooltip: context.tr('remove'),
                  icon: const Icon(Icons.favorite_rounded),
                  onPressed: () => lib.toggleSaved(r.id),
                ),
              ),
            ),
        ]);
      },
    );
  }
}

class _HistoryTab extends StatelessWidget {
  const _HistoryTab();
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final t = Theme.of(context);
    final content = context.read<ContentProvider>();
    final ml = MaterialLocalizations.of(context);
    if (lib.history.isEmpty) {
      return ListView(padding: const EdgeInsets.all(16), children: [
        _Empty(emoji: '🍳', text: context.tr('no_history')),
      ]);
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
      itemCount: lib.history.length,
      itemBuilder: (ctx, i) {
        final h = lib.history[i];
        final c = content.country(h.countryId);
        final rating = switch (h.rating) { 'love' => '😍', 'ok' => '🙂', 'no' => '😕', _ => '' };
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: Text(c?.flagEmoji ?? '🍽️', style: const TextStyle(fontSize: 28)),
            title: Text(h.recipeTitle, style: t.textTheme.titleSmall),
            subtitle: Text([
              ml.formatMediumDate(h.startTime),
              if (h.photoChecks.isNotEmpty) context.tr('n_photo_checks', {'n': h.photoChecks.length}),
              if (h.videoWatched) context.tr('watched_video'),
            ].join(' · ')),
            trailing: Text(rating, style: const TextStyle(fontSize: 22)),
            onTap: () async {
              final r = await content.recipe(h.recipeId);
              if (r != null && context.mounted) openRecipe(context, r);
            },
          ),
        );
      },
    );
  }
}

class _PantryTab extends StatelessWidget {
  const _PantryTab();
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final content = context.read<ContentProvider>();
    final keys = lib.myPantry.toList()..sort();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 30), children: [
      Text(context.tr('my_pantry_sub'), style: Theme.of(context).textTheme.bodyMedium),
      const SizedBox(height: 10),
      FilledButton.tonalIcon(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PantrySearchScreen())),
        icon: const Icon(Icons.add_rounded),
        label: Text(context.tr('add_pantry_items')),
      ),
      const SizedBox(height: 10),
      if (keys.isEmpty) _Empty(emoji: '🧺', text: context.tr('pantry_empty')),
      for (final k in keys)
        FutureBuilder(
          future: k.startsWith('name:') ? Future.value(null) : content.repo.pantryItem(k),
          builder: (ctx, s) {
            final name = s.data?.localizedName(context.lang) ??
                (k.startsWith('name:') ? k.substring(5) : k.split('-').skip(1).join(' '));
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.check_circle_rounded),
                title: Text(name),
                trailing: IconButton(
                  tooltip: context.tr('remove'),
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => lib.togglePantry(k),
                ),
              ),
            );
          },
        ),
    ]);
  }
}

class _BudgetTab extends StatelessWidget {
  const _BudgetTab();
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final b = context.watch<LibraryProvider>().budgetPlan;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 30), children: [
      if (b == null)
        _Empty(emoji: '💷', text: context.tr('no_budget_yet'))
      else
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('my_budget'), style: t.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(context.tr('budget_summary', {
                'total': formatMoney((b['total'] as num).toDouble(), '${b['location']}'),
                'budget': formatMoney((b['budget'] as num).toDouble(), '${b['location']}'),
                'n': b['family'],
                'meals': b['meals'],
              }), style: t.textTheme.bodyLarge),
            ]),
          ),
        ),
      const SizedBox(height: 10),
      FilledButton.tonalIcon(
        onPressed: () async {
          if (await requireLogin(context, 'login_reason_budget') && context.mounted) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const BudgetScreen()));
          }
        },
        icon: const Icon(Icons.savings_outlined),
        label: Text(context.tr('eat_on_a_budget')),
      ),
    ]);
  }
}

class _RequestsTab extends StatelessWidget {
  const _RequestsTab();
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final content = context.read<ContentProvider>();
    final ml = MaterialLocalizations.of(context);
    if (lib.requests.isEmpty) {
      return ListView(padding: const EdgeInsets.all(16), children: [_Empty(emoji: '🗳️', text: context.tr('no_requests'))]);
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 30), children: [
      for (final r in lib.requests)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: Text(content.country('${r['countryId']}')?.flagEmoji ?? '🌍', style: const TextStyle(fontSize: 26)),
            title: Text('${r['dishName']}'),
            subtitle: Text([
              context.tr('${r['type']}'.startsWith('submitted') ? 'request_submitted' : 'request_voted'),
              ml.formatMediumDate(DateTime.tryParse('${r['at']}') ?? DateTime.now()),
            ].join(' · ')),
            trailing: Text(context.tr('request_status_pending'), style: Theme.of(context).textTheme.labelSmall),
          ),
        ),
    ]);
  }
}

class _AllergiesTab extends StatelessWidget {
  const _AllergiesTab();
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final allergies = context.watch<AllergyProvider>();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 30), children: [
      FilledButton.tonalIcon(
        onPressed: () => openAllergyCheck(context),
        icon: const Icon(Icons.health_and_safety_rounded),
        label: Text(context.tr('check_my_allergies')),
      ),
      const SizedBox(height: 16),
      if (!auth.isSignedIn)
        SoftCard(
          child: Column(children: [
            const IfeeIcon(pose: IfeePose.allergies, dimension: 96),
            Text(context.tr('login_reason_allergy'), textAlign: TextAlign.center),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const LoginScreen(returnAfter: true))),
              child: Text(context.tr('log_in_or_sign_up')),
            ),
          ]),
        )
      else
        AllergyForm(
          key: ValueKey(allergies.profile.allergens.length + allergies.profile.custom.length),
          initial: allergies.profile,
          onSave: (p) {
            allergies.save(p);
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('allergies_saved'))));
          },
        ),
    ]);
  }
}

class _SettingsTab extends StatelessWidget {
  const _SettingsTab();
  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>();
    final auth = context.watch<AuthService>();
    final lang = languageFor(s.lang);
    return ListView(padding: const EdgeInsets.only(bottom: 30), children: [
      ListTile(
        leading: const Icon(Icons.language_rounded),
        title: Text(context.tr('language')),
        subtitle: Text('${lang.flag} ${lang.nativeName}'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LanguageSettingsScreen())),
      ),
      ListTile(
        leading: const Icon(Icons.straighten_rounded),
        title: Text(context.tr('measurement')),
        trailing: DropdownButton<String?>(
          value: s.measurementOverride,
          underline: const SizedBox.shrink(),
          onChanged: s.setMeasurementOverride,
          items: [
            DropdownMenuItem(value: null, child: Text(context.tr('measurement_auto'))),
            DropdownMenuItem(value: 'cups', child: Text(context.tr('units_cups'))),
            DropdownMenuItem(value: 'grams', child: Text(context.tr('units_grams'))),
            DropdownMenuItem(value: 'gramsSpoons', child: Text(context.tr('units_spoons'))),
          ],
        ),
      ),
      SwitchListTile(
        secondary: const Icon(Icons.notifications_active_outlined),
        title: Text(context.tr('notifications')),
        subtitle: Text(context.tr('notifications_sub')),
        value: s.alerts,
        onChanged: s.setAlerts,
      ),
      ListTile(
        leading: const Icon(Icons.home_outlined),
        title: Text(context.tr('where_i_live')),
        trailing: DropdownButton<String>(
          value: s.location,
          underline: const SizedBox.shrink(),
          onChanged: (v) => v == null ? null : s.setLocation(v),
          items: [
            for (final (code, flag, key) in kLocations)
              DropdownMenuItem(value: code, child: Text('$flag ${context.tr(key)}')),
          ],
        ),
      ),
      ListTile(
        leading: const Icon(Icons.dark_mode_outlined),
        title: Text(context.tr('appearance')),
        trailing: SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [
            ButtonSegment(value: ThemeMode.system, icon: const Icon(Icons.brightness_auto_rounded), tooltip: context.tr('theme_system')),
            ButtonSegment(value: ThemeMode.light, icon: const Icon(Icons.light_mode_rounded), tooltip: context.tr('theme_light')),
            ButtonSegment(value: ThemeMode.dark, icon: const Icon(Icons.dark_mode_rounded), tooltip: context.tr('theme_dark')),
          ],
          selected: {s.themeMode},
          onSelectionChanged: (v) => s.setThemeMode(v.first),
        ),
      ),
      SwitchListTile(
        secondary: const Icon(Icons.swap_horiz_rounded),
        title: Text(context.tr('auto_swap')),
        subtitle: Text(context.tr('auto_swap_sub')),
        value: s.autoSwap,
        onChanged: s.setAutoSwap,
      ),
      SwitchListTile(
        secondary: const Icon(Icons.record_voice_over_outlined),
        title: Text(context.tr('voice_readout')),
        value: s.voice,
        onChanged: s.setVoice,
      ),
      SwitchListTile(
        secondary: const Icon(Icons.restaurant_menu_rounded),
        title: Text(context.tr('default_chef_mode')),
        value: s.chefMode,
        onChanged: s.setChefMode,
      ),
      ListTile(
        leading: const Icon(Icons.shopping_basket_outlined),
        title: Text(context.tr('pantry_engine')),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PantrySearchScreen())),
      ),
      ListTile(
        leading: const Icon(Icons.info_outline_rounded),
        title: Text(context.tr('about_ifood')),
        subtitle: Text(context.tr('tagline')),
        onTap: () => showAboutDialog(context: context, applicationName: 'IFOOD', applicationVersion: '3.0.0 (MVP)'),
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.logout_rounded, color: Color(0xFFC0532B)),
        title: Text(context.tr(auth.isSignedIn ? 'log_out' : 'leave_guest_mode'),
            style: const TextStyle(color: Color(0xFFC0532B), fontWeight: FontWeight.w600)),
        onTap: () async {
          final ok = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: Text(c.tr('log_out')),
              content: Text(c.tr('log_out_body')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.tr('cancel'))),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(c.tr('log_out'))),
              ],
            ),
          );
          if (ok != true || !context.mounted) return;
          await auth.signOut();
          if (context.mounted) {
            Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const SplashScreen()), (_) => false);
          }
        },
      ),
    ]);
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.emoji, required this.text});
  final String emoji, text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Column(children: [
          const IfeeIcon(pose: IfeePose.waving, size: IfeeSize.medium),
          const SizedBox(height: 6),
          Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
        ]),
      );
}
