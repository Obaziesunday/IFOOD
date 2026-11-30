import 'package:flutter/material.dart';

/// IFOOD design tokens — clean, soft, premium, calm.
class Ds {
  /// Brand: deep blue gradient #1E3A8A → #2563EB.
  static const blueDeep = Color(0xFF1E3A8A);
  static const blue = Color(0xFF2563EB);
  static const blueLight = Color(0xFF60A5FA);
  static const sky = Color(0xFFBFD3F5);
  static const pillGrey = Color(0xFF374151);

  /// Dark navy Home + bottom bar.
  static const night = Color(0xFF0B1630);
  static const nightCard = Color(0xFF14213F);
  static const nightLine = Color(0x2EFFFFFF);
  static const nightText = Color(0xFFB8C2D8);
  static const orange = Color(0xFFFF9F43);
  static const navy = Color(0xFF1A2A4A);
  static const bg = Color(0xFFF5F8FC);
  static const card = Colors.white;
  static const grey = Color(0xFF8A94A6);
  static const line = Color(0xFFE6ECF4);
  static const badgeRed = Color(0xFFFF4D5E);

  static const rCard = 20.0;
  static const rHero = 24.0;
  static const rPill = 28.0;

  static const blueGradient = LinearGradient(colors: [blueDeep, blue], begin: Alignment.topLeft, end: Alignment.bottomRight);

  static List<BoxShadow> shadow(BuildContext context) => Theme.of(context).brightness == Brightness.dark
      ? const []
      : [
          BoxShadow(color: navy.withValues(alpha: 0.07), blurRadius: 24, offset: const Offset(0, 8)),
          BoxShadow(color: navy.withValues(alpha: 0.03), blurRadius: 4, offset: const Offset(0, 1)),
        ];

  /// Page background: light blue at the top fading to white.
  static BoxDecoration pageBackground(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: dark
            ? const [Color(0xFF1C2B47), Color(0xFF121A2B), Color(0xFF0E1422)]
            : const [sky, Color(0xFFDCE9F6), bg, Colors.white],
        stops: dark ? const [0, 0.35, 1] : const [0, 0.16, 0.42, 1],
      ),
    );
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
