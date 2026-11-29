import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../models/recipe.dart';
import '../services/auth_service.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../state/settings_provider.dart';
import '../state/taste_provider.dart';
import '../widgets/recipe_card.dart';
import 'language_settings_screen.dart';
import 'onboarding_screen.dart' show kLocations;
import 'pantry_search_screen.dart';

/// Saved / Profile tab: saved recipes, cooked history, My Pantry and Settings.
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
        length: 4,
        child: NestedScrollView(
          headerSliverBuilder: (ctx, _) => [
            SliverToBoxAdapter(child: _Header()),
            SliverToBoxAdapter(
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelStyle: t.textTheme.titleSmall,
                tabs: [
                  Tab(text: context.tr('saved')),
                  Tab(text: context.tr('cooked_history')),
                  Tab(text: context.tr('my_pantry')),
                  Tab(text: context.tr('settings')),
                ],
              ),
            ),
          ],
          body: TabBarView(children: [
            _SavedTab(videoOnly: _videoOnly, onVideoOnly: (v) => setState(() => _videoOnly = v)),
            const _HistoryTab(),
            const _PantryTab(),
            const _SettingsTab(),
          ]),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final auth = context.watch<AuthService>();
    final taste = context.watch<TasteProvider>();
    final content = context.read<ContentProvider>();
    final sum = taste.summary();
    final top = content.country(sum.topCountry);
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
          CircleAvatar(
            radius: 28,
            backgroundColor: t.colorScheme.primary,
            child: Text(
              auth.displayName.isNotEmpty ? auth.displayName[0].toUpperCase() : '🍽️',
              style: TextStyle(fontSize: 22, color: t.colorScheme.onPrimary),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(auth.displayName.isNotEmpty ? auth.displayName : context.tr('guest_cook'),
                  style: t.textTheme.titleLarge),
              Text(
                auth.available
                    ? context.tr(auth.isGoogle ? 'signed_in_google' : 'signed_in_anon')
                    : context.tr('offline_mode'),
                style: t.textTheme.bodySmall,
              ),
            ]),
          ),
          if (auth.available && !auth.isGoogle)
            OutlinedButton(
              onPressed: () async {
                final err = await auth.signInWithGoogle();
                if (err != null && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                }
              },
              child: Text(context.tr('sign_in_google')),
            ),
        ]),
        if (parts.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.colorScheme.secondary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text('👅 ${parts.join(' · ')}', style: t.textTheme.bodyMedium),
          ),
        ],
      ]),
    );
  }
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

class _SettingsTab extends StatelessWidget {
  const _SettingsTab();
  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>();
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
        leading: const Icon(Icons.home_outlined),
        title: Text(context.tr('where_i_live')),
        subtitle: Text(context.tr(kLocations.firstWhere((l) => l.$1 == s.location).$3)),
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
        onTap: () => showAboutDialog(context: context, applicationName: 'IFOOD', applicationVersion: '1.0.0 (MVP)'),
      ),
    ]);
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.emoji, required this.text});
  final String emoji, text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 30),
        child: Column(children: [
          Text(emoji, style: const TextStyle(fontSize: 44)),
          const SizedBox(height: 10),
          Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
        ]),
      );
}
