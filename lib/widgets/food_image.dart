import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../models/recipe.dart';
import '../state/content_provider.dart';

/// Every dish photo in IFOOD goes through here.
/// Loading: a soft shimmer, then the photo fades in. No photo / photo fails: a clean card in the
/// country's colours with the dish emoji and name — never a broken icon or an empty grey box.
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
    final fallback = DishPlaceholder(
      title: recipe.localizedTitle(context.lang),
      emoji: recipe.emoji,
      from: country?.primaryColor ?? const Color(0xFF8A4B2A),
      to: country?.accentColor ?? const Color(0xFFE8A33D),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        height: height,
        width: width,
        child: NetPhoto(url: recipe.imageUrl, fallback: fallback, width: width, height: height),
      ),
    );
  }
}

/// A network photo with shimmer while loading, a fade-in when ready and [fallback] on any error.
/// Mobile/desktop: cached on disk (CachedNetworkImage). Web: the browser's HTTP cache; hosts without
/// CORS headers still show (as a plain <img>).
class NetPhoto extends StatelessWidget {
  const NetPhoto({super.key, required this.url, required this.fallback, this.width, this.height, this.fit = BoxFit.cover});
  final String url;
  final Widget fallback;
  final double? width;
  final double? height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return fallback;
    final w = width ?? double.infinity, h = height ?? double.infinity;
    if (!kIsWeb) {
      return CachedNetworkImage(
        imageUrl: url,
        fit: fit,
        width: w,
        height: h,
        fadeInDuration: const Duration(milliseconds: 350),
        placeholder: (_, _) => const Shimmer(),
        errorWidget: (_, _, _) => fallback,
      );
    }
    return Image.network(
      url,
      webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
      fit: fit,
      width: w,
      height: h,
      errorBuilder: (_, _, _) => fallback,
      frameBuilder: (_, child, frame, sync) {
        if (sync) return child;
        return Stack(fit: StackFit.passthrough, children: [
          if (frame == null) const Positioned.fill(child: Shimmer()),
          AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: const Duration(milliseconds: 350), curve: Curves.easeOut, child: child),
        ]);
      },
    );
  }
}

/// Soft cream shimmer used while a photo loads.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key});
  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = _c.value * 3 - 1; // -1 → 2: the light band sweeps left to right
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment(t - 1, -0.3),
                end: Alignment(t + 1, 0.3),
                colors: const [Ds.creamDeep, Color(0xFFFBF5EC), Ds.creamDeep],
                stops: const [0.25, 0.5, 0.75],
              ),
            ),
          );
        },
      );
}

/// No professional photo of this dish yet: the country's colours as a gradient, the dish emoji large,
/// and the dish name in Poppins Bold.
class DishPlaceholder extends StatelessWidget {
  const DishPlaceholder({super.key, required this.title, required this.emoji, required this.from, required this.to});
  final String title;
  final String emoji;
  final Color from;
  final Color to;

  /// Keeps white text readable on very light flag colours (white, yellow).
  static Color _deepen(Color c, double minDark) {
    final hsl = HSLColor.fromColor(c);
    return hsl.lightness > minDark ? hsl.withLightness(minDark).toColor() : c;
  }

  @override
  Widget build(BuildContext context) {
    final a = _deepen(from, 0.38), b = _deepen(Color.lerp(to, from, 0.25)!, 0.5);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, b]),
      ),
      child: LayoutBuilder(builder: (context, box) {
        final small = box.maxWidth < 120 || box.maxHeight < 90;
        final emojiPx = (box.maxHeight.isFinite ? box.maxHeight : 200) * (small ? 0.42 : 0.34);
        return Padding(
          padding: EdgeInsets.all(small ? 6 : 14),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: small ? 100 : 260),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(emoji, style: TextStyle(fontSize: emojiPx.clamp(22, 72).toDouble(), height: 1.1)),
                  SizedBox(height: small ? 2 : 8),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: small ? 2 : 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontWeight: FontWeight.w700,
                      fontSize: small ? 12 : 19,
                      height: 1.15,
                      color: Colors.white,
                      shadows: const [Shadow(color: Color(0x55000000), blurRadius: 6, offset: Offset(0, 1))],
                    ),
                  ),
                ]),
              ),
            ),
          ),
        );
      }),
    );
  }
}
