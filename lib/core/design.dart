import 'package:flutter/material.dart';

/// IFOOD design tokens — clean, soft, premium, calm.
class Ds {
  // ---- Editorial cream design system (owner's screenshots).
  static const cream = Color(0xFFFFF9F0); // page background
  static const creamDeep = Color(0xFFF5EDE1); // pills, rows, search bar
  static const ink = Color(0xFF111111); // text, active, black pills
  static const red = Color(0xFFB3261E); // small uppercase labels, SAVED pill, "See all"
  static const peach = Color(0xFFF4DCCB);
  static const mint = Color(0xFFDCE7D8);
  static const butter = Color(0xFFF6EBC2);
  static const blush = Color(0xFFFBE4E6);
  static const sage = Color(0xFFDCE8D6); // chips
  static const pastels = [peach, mint, butter, blush];

  /// Accent (was blue): now ink black everywhere.
  static const blueDeep = ink;
  static const blue = ink;
  static const blueLight = Color(0xFF3A3A3A);
  static const sky = creamDeep;
  static const navy = ink;
  static const bg = cream;
  static const card = Colors.white;
  static const grey = Color(0xFF6B6B6B);
  static const line = Color(0xFFE9DFD1);
  static const badgeRed = red;
  static const pillGrey = creamDeep;

  // Former dark-Home tokens, now cream.
  static const night = cream;
  static const nightCard = creamDeep;
  static const nightLine = line;
  static const nightText = grey;
  static const orange = red;

  static const rCard = 20.0;
  static const rHero = 24.0;
  static const rPill = 28.0;

  /// Solid black (no gradients in this design).
  static const blueGradient = LinearGradient(colors: [ink, ink]);

  /// Serif heading style (Playfair Display).
  static TextStyle serif(double size, {Color color = ink, FontWeight weight = FontWeight.w700, double height = 1.15}) => TextStyle(
        fontFamily: 'Playfair',
        fontSize: size,
        color: color,
        height: height,
        fontWeight: weight,
        fontVariations: [FontVariation('wght', weight.value.toDouble())],
      );

  /// Small red uppercase label: "RECIPE OF THE DAY".
  static const redLabel = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, letterSpacing: 1.4, color: red);

  static List<BoxShadow> shadow(BuildContext context) => const [];

  /// Page background: plain cream.
  static BoxDecoration pageBackground(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(color: dark ? const Color(0xFF15110E) : cream);
  }
}

/// Small caps label: "TUESDAY, NOV 10", "TASTE TRUST SCORE".
class CapsLabel extends StatelessWidget {
  const CapsLabel(this.text, {super.key, this.color, this.size = 11.5});
  final String text;
  final Color? color;
  final double size;
  @override
  Widget build(BuildContext context) => Text(
        text.toUpperCase(),
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: size,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.1,
          color: color ?? Ds.grey,
        ),
      );
}

/// White rounded card with the soft shadow.
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = Ds.rCard, this.onTap, this.color});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.surfaceContainerLowest;
    // Cream rows / cards with soft rounded corners (no shadow).
    return Container(
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(radius), boxShadow: Ds.shadow(context)),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      ),
    );
  }
}

/// Wraps every route in the soft gradient (scaffolds are transparent).
class GradientPageTransitionsBuilder extends PageTransitionsBuilder {
  const GradientPageTransitionsBuilder();
  static const _inner = FadeForwardsPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation, Widget child) =>
      _inner.buildTransitions(route, context, animation, secondaryAnimation, GradientBackground(child: child));
}

class GradientBackground extends StatelessWidget {
  const GradientBackground({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(decoration: Ds.pageBackground(context), child: child);
}
