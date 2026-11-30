import 'package:flutter/material.dart';

import '../core/design.dart';
import '../core/theme.dart';
import '../models/recipe.dart';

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
    final fallback = _Illustrated(emoji: recipe.emoji, seed: recipe.id.codeUnits.fold(0, (a, c) => a + c), emojiSize: emojiSize);
    final url = recipe.imageUrl.isNotEmpty ? recipe.imageUrl : (recipe.video?.thumbnailUrl ?? '');
    final child = url.isEmpty
        ? fallback
        : Image.network(
            url,
            fit: BoxFit.cover,
            width: width,
            height: height,
            errorBuilder: (_, _, _) => fallback,
            loadingBuilder: (c, w, p) => p == null ? w : const ColoredBox(color: Ds.creamDeep),
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(height: height, width: width, child: child),
    );
  }
}

/// No photo yet: a flat pastel tile (peach / mint / butter / blush) with the dish emoji.
class _Illustrated extends StatelessWidget {
  const _Illustrated({required this.emoji, required this.seed, required this.emojiSize});
  final String emoji;
  final int seed;
  final double emojiSize;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Ds.pastels[seed % Ds.pastels.length],
        child: Center(child: Text(emoji, style: TextStyle(fontSize: emojiSize))),
      );
}
