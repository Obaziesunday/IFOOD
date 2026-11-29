import 'package:flutter/material.dart';

import '../models/country.dart';

const kRadius = 20.0;
const kCream = Color(0xFFFBF6EE);
const kInk = Color(0xFF1F1A16);
const kDarkBg = Color(0xFF15110E);
const kDarkSurface = Color(0xFF221C17);
const kYoutubeRed = Color(0xFFFF0000);

/// Brand palette used before a country is picked.
const kBrandPrimary = Color(0xFFC0532B);
const kBrandSecondary = Color(0xFFF2B33D);

Color _readable(Color c, Brightness b) {
  final hsl = HSLColor.fromColor(c);
  if (b == Brightness.dark && hsl.lightness < 0.45) return hsl.withLightness(0.62).toColor();
  if (b == Brightness.light && hsl.lightness > 0.6) return hsl.withLightness(0.42).toColor();
  return c;
}

class AppTheme {
  static ThemeData build({required Brightness brightness, Country? country}) {
    final dark = brightness == Brightness.dark;
    final rawPrimary = country?.primaryColor ?? kBrandPrimary;
    final rawSecondary = country?.accentColor ?? kBrandSecondary;
    final primary = _readable(rawPrimary, brightness);
    final scheme = ColorScheme.fromSeed(
      seedColor: rawPrimary,
      brightness: brightness,
    ).copyWith(
      primary: primary,
      onPrimary: primary.computeLuminance() > 0.5 ? kInk : Colors.white,
      secondary: _readable(rawSecondary, brightness),
      onSecondary: rawSecondary.computeLuminance() > 0.5 ? kInk : Colors.white,
      surface: dark ? kDarkBg : kCream,
      onSurface: dark ? const Color(0xFFF3ECE3) : kInk,
      surfaceContainerLowest: dark ? kDarkSurface : Colors.white,
      surfaceContainerLow: dark ? const Color(0xFF2A231D) : const Color(0xFFF6EEE2),
      surfaceContainer: dark ? const Color(0xFF2F2721) : const Color(0xFFF0E6D8),
    );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: brightness, fontFamily: 'Inter');
    final tt = base.textTheme;
    TextStyle? h(TextStyle? s, FontWeight w) => s?.copyWith(fontFamily: 'Poppins', fontWeight: w, letterSpacing: -0.2);
    final text = tt.copyWith(
      displayLarge: h(tt.displayLarge, FontWeight.w700),
      displayMedium: h(tt.displayMedium, FontWeight.w700),
      displaySmall: h(tt.displaySmall, FontWeight.w700),
      headlineLarge: h(tt.headlineLarge, FontWeight.w700),
      headlineMedium: h(tt.headlineMedium, FontWeight.w700),
      headlineSmall: h(tt.headlineSmall, FontWeight.w600),
      titleLarge: h(tt.titleLarge, FontWeight.w600),
      titleMedium: h(tt.titleMedium, FontWeight.w600),
      titleSmall: h(tt.titleSmall, FontWeight.w600),
    );
    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLowest,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadius)),
        clipBehavior: Clip.antiAlias,
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: const StadiumBorder(),
        side: BorderSide(color: scheme.outlineVariant),
        labelStyle: text.labelLarge,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: text.titleSmall,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: text.titleSmall,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: scheme.outlineVariant)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: scheme.primary, width: 1.6)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        indicatorColor: scheme.primary.withValues(alpha: 0.14),
        labelTextStyle: WidgetStatePropertyAll(text.labelSmall?.copyWith(fontWeight: FontWeight.w600)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }
}

List<BoxShadow> softShadow(BuildContext context) => Theme.of(context).brightness == Brightness.dark
    ? const []
    : [BoxShadow(color: const Color(0xFF5A3A1E).withValues(alpha: 0.08), blurRadius: 24, offset: const Offset(0, 10))];
