import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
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
    final fallback = _NameCard(
      title: recipe.localizedTitle(context.lang),
      country: country?.localizedName(context.lang) ?? '',
      seed: recipe.id.codeUnits.fold(0, (a, c) => a + c),
    );
    final url = recipe.imageUrl.isNotEmpty ? recipe.imageUrl : (recipe.video?.thumbnailUrl ?? '');
    final child = url.isEmpty
        ? fallback
        : Image.network(
            url,
            // Photo hosts without CORS headers still show (as a plain <img>) on the web.
            webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
            fit: BoxFit.cover,
            width: width ?? double.infinity,
            height: height ?? double.infinity,
            errorBuilder: (_, _, _) => fallback,
            loadingBuilder: (c, w, p) => p == null ? w : const ColoredBox(color: Ds.creamDeep),
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(height: height, width: width, child: child),
    );
  }
}

/// No real photo of this dish exists yet: an editorial name card (dish name in the serif
/// heading font, country underneath) on a flat pastel — never an emoji or cartoon.
class _NameCard extends StatelessWidget {
  const _NameCard({required this.title, required this.country, required this.seed});
  final String title;
  final String country;
  final int seed;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Ds.pastels[seed % Ds.pastels.length],
        child: LayoutBuilder(builder: (context, box) {
          final small = box.maxWidth < 110;
          return Padding(
            padding: EdgeInsets.all(small ? 6 : 14),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: small ? 90 : 240),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(title,
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Ds.serif(small ? 13 : 22, height: 1.1)),
                    if (!small && country.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(country.toUpperCase(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 10.5, letterSpacing: 1.6, fontWeight: FontWeight.w700, color: Ds.grey)),
                    ],
                  ]),
                ),
              ),
            ),
          );
        }),
      );
}
