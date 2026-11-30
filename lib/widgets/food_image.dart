import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../models/recipe.dart';
import '../state/content_provider.dart';

/// Recipe image with graceful fallbacks: imageUrl → YouTube thumbnail → illustrated card.
class FoodImage extends StatelessWidget {
  const FoodImage({super.key, required this.recipe, this.height, this.width, this.radius = kRadius, this.emojiSize = 56});

  final Recipe recipe;
  final double? height;
  final double? width;
  final double radius;
  final double emojiSize;

  @override
  Widget build(BuildContext context) {
    final country = context.read<ContentProvider>().country(recipe.countryId);
    final fallback = _Illustrated(
      emoji: recipe.emoji,
      a: country?.primaryColor ?? kBrandPrimary,
      b: country?.accentColor ?? kBrandSecondary,
      flag: country?.flagEmoji,
      emojiSize: emojiSize,
    );
    final url = recipe.imageUrl.isNotEmpty ? recipe.imageUrl : (recipe.video?.thumbnailUrl ?? '');
    final child = url.isEmpty
        ? fallback
        : Image.network(
            url,
            fit: BoxFit.cover,
            width: width,
            height: height,
            errorBuilder: (_, _, _) => fallback,
            loadingBuilder: (c, w, p) => p == null ? w : fallback,
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(height: height, width: width, child: child),
    );
  }
}

class _Illustrated extends StatelessWidget {
  const _Illustrated({required this.emoji, required this.a, required this.b, this.flag, required this.emojiSize});
  final String emoji;
  final Color a;
  final Color b;
  final String? flag;
  final double emojiSize;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(a, Colors.white, 0.82)!, Color.lerp(Color.lerp(a, b, 0.5)!, Colors.white, 0.7)!],
        ),
      ),
      child: Stack(fit: StackFit.expand, children: [
        Positioned(
          right: -20,
          top: -20,
          child: Container(
            width: 110,
            height: 110,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.4)),
          ),
        ),
        Positioned(
          left: -30,
          bottom: -30,
          child: Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.3)),
          ),
        ),
        Center(child: Text(emoji, style: TextStyle(fontSize: emojiSize))),
      ]),
    );
  }
}
