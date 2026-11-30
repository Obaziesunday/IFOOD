import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../models/recipe.dart';
import '../screens/recipe_detail_screen.dart';
import '../services/dish_facts.dart';
import '../state/content_provider.dart';
import 'food_image.dart';

void openRecipe(BuildContext context, Recipe r) {
  context.read<ContentProvider>().remember([r]);
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecipeDetailScreen(recipeId: r.id, initial: r)));
}

/// Small red play badge shown on cards whose recipe has a video.
class PlayBadge extends StatelessWidget {
  const PlayBadge({super.key, this.size = 26});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: kYoutubeRed, borderRadius: BorderRadius.circular(size * 0.3)),
        child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: size * 0.75),
      );
}

String timeLabel(BuildContext context, int min) {
  if (min <= 0) return '—';
  if (min < 60) return context.tr('minutes_short', {'n': min});
  final h = min ~/ 60, m = min % 60;
  return m == 0 ? context.tr('hours_short', {'n': h}) : context.tr('hours_minutes_short', {'h': h, 'm': m});
}

/// Carousel card: image, title, time, play icon if video.
class RecipeCard extends StatelessWidget {
  const RecipeCard({super.key, required this.recipe, this.width = 200, this.imageHeight = 150, this.subtitle});
  final Recipe recipe;
  final double width;
  final double imageHeight;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final country = context.read<ContentProvider>().country(recipe.countryId);
    return SizedBox(
      width: width,
      child: Card(
        child: InkWell(
          onTap: () => openRecipe(context, recipe),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Stack(children: [
              FoodImage(recipe: recipe, height: imageHeight, width: width, radius: 0),
              if (recipe.hasVideo) const Positioned(right: 10, top: 10, child: PlayBadge()),
              if (country != null)
                Positioned(
                  left: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                    child: Text(country.flagEmoji, style: const TextStyle(fontSize: 13)),
                  ),
                ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(recipe.localizedTitle(context.lang),
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
                const SizedBox(height: 4),
                Row(children: [
                  Icon(Icons.schedule_rounded, size: 14, color: t.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(subtitle ?? timeLabel(context, recipe.totalMin),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// List row used in Explore All / search / saved.
class RecipeTile extends StatelessWidget {
  const RecipeTile({super.key, required this.recipe, this.trailing, this.onTap});
  final Recipe recipe;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final country = context.read<ContentProvider>().country(recipe.countryId);
    return Card(
      child: InkWell(
        onTap: onTap ?? () => openRecipe(context, recipe),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            Stack(children: [
              FoodImage(recipe: recipe, height: 76, width: 76, radius: 14, emojiSize: 32),
              if (recipe.hasVideo) const Positioned(right: 4, bottom: 4, child: PlayBadge(size: 20)),
            ]),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(recipe.localizedTitle(context.lang),
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
                if (recipe.description.isNotEmpty)
                  Text(recipe.description,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (country != null) Text(country.flagEmoji, style: const TextStyle(fontSize: 12)),
                  TypeBadge(recipe: recipe),
                  Text(timeLabel(context, recipe.totalMin),
                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  if (recipe.isSpicy) const Text('🌶️', style: TextStyle(fontSize: 12)),
                  if (recipe.isVegetarian) const Text('🌱', style: TextStyle(fontSize: 12)),
                ]),
              ]),
            ),
            ?trailing,
          ]),
        ),
      ),
    );
  }
}

class TypeBadge extends StatelessWidget {
  const TypeBadge({super.key, required this.recipe});
  final Recipe recipe;
  @override
  Widget build(BuildContext context) {
    final sig = recipe.isSignature;
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: sig ? c.primary.withValues(alpha: 0.12) : c.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        sig ? '★ ${context.tr('badge_signature')}' : context.tr(difficultyKey(recipe)),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: sig ? c.primary : c.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onAction, this.subtitle});
  final String title;
  final String? subtitle;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 12, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: t.textTheme.titleLarge),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(subtitle!, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ),
          ]),
        ),
        if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
      ]),
    );
  }
}
