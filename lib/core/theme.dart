import 'package:flutter/material.dart';

import '../models/country.dart';
import 'design.dart';

const kRadius = 20.0;
const kCream = Color(0xFFFBF6EE);
const kInk = Ds.navy;
const kDarkBg = Color(0xFF15110E);
const kDarkSurface = Color(0xFF221C17);
const kYoutubeRed = Color(0xFFFF0000);

/// Brand palette used before a country is picked.
const kBrandPrimary = Ds.blue;
const kBrandSecondary = Ds.blueLight;

class AppTheme {
  /// Blue design system. [country] is accepted for API compatibility; country colours are
  /// now used only as accents on country cards and pages, never for the whole app.
  static ThemeData build({required Brightness brightness, Country? country}) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF8A6A4A), brightness: brightness).copyWith(
      primary: dark ? const Color(0xFFF5EDE1) : Ds.ink,
      onPrimary: dark ? Ds.ink : Colors.white,
      secondary: dark ? const Color(0xFFF5EDE1) : Ds.ink,
      onSecondary: dark ? Ds.ink : Colors.white,
      tertiary: Ds.red,
      surface: dark ? const Color(0xFF15110E) : Ds.cream,
      onSurface: dark ? const Color(0xFFF5EDE1) : Ds.ink,
      onSurfaceVariant: dark ? const Color(0xFFB5A898) : Ds.grey,
      surfaceContainerLowest: dark ? const Color(0xFF221C17) : Ds.creamDeep,
      surfaceContainerLow: dark ? const Color(0xFF2A231D) : const Color(0xFFF8F1E6),
      surfaceContainer: dark ? const Color(0xFF332A22) : const Color(0xFFEFE5D6),
      outlineVariant: dark ? const Color(0xFF3D332A) : Ds.line,
      error: Ds.red,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: brightness, fontFamily: 'Inter');
    final tt = base.textTheme.apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
    // Headings: bold editorial serif. Titles in lists and body: clean sans.
    TextStyle? h(TextStyle? s, FontWeight w) =>
        s?.copyWith(fontFamily: 'Playfair', fontWeight: w, fontVariations: [FontVariation('wght', w.value.toDouble())], letterSpacing: -0.2);
    TextStyle? sans(TextStyle? s, FontWeight w) => s?.copyWith(fontFamily: 'Inter', fontWeight: w);
    final text = tt.copyWith(
      displayLarge: h(tt.displayLarge, FontWeight.w700),
      displayMedium: h(tt.displayMedium, FontWeight.w700),
      displaySmall: h(tt.displaySmall, FontWeight.w700),
      headlineLarge: h(tt.headlineLarge, FontWeight.w700),
      headlineMedium: h(tt.headlineMedium, FontWeight.w700),
      headlineSmall: h(tt.headlineSmall, FontWeight.w700),
      titleLarge: h(tt.titleLarge, FontWeight.w700),
      titleMedium: sans(tt.titleMedium, FontWeight.w600),
      titleSmall: sans(tt.titleSmall, FontWeight.w600),
      bodyMedium: tt.bodyMedium?.copyWith(color: scheme.onSurface),
      bodySmall: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
    );
    final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rPill));
    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: scheme.surface,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: GradientPageTransitionsBuilder(),
        TargetPlatform.iOS: GradientPageTransitionsBuilder(),
        TargetPlatform.macOS: GradientPageTransitionsBuilder(),
        TargetPlatform.windows: GradientPageTransitionsBuilder(),
        TargetPlatform.linux: GradientPageTransitionsBuilder(),
        TargetPlatform.fuchsia: GradientPageTransitionsBuilder(),
      }),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface, fontSize: 22),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
        clipBehavior: Clip.antiAlias,
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: const StadiumBorder(),
        side: BorderSide.none,
        backgroundColor: dark ? scheme.surfaceContainer : Ds.sage,
        selectedColor: dark ? const Color(0xFFF5EDE1) : Ds.ink,
        secondarySelectedColor: Ds.ink,
        checkmarkColor: dark ? Ds.ink : Colors.white,
        // Selected chips (Filter and Choice) are filled dark, so their text flips to light.
        labelStyle: text.labelLarge?.copyWith(
          color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? (dark ? Ds.ink : Colors.white) : scheme.onSurface),
        ),
        secondaryLabelStyle: text.labelLarge?.copyWith(color: Colors.white),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: dark ? const Color(0xFFF5EDE1) : Ds.ink,
          foregroundColor: dark ? Ds.ink : Colors.white,
          minimumSize: const Size(48, 52),
          shape: pill,
          textStyle: text.titleSmall?.copyWith(letterSpacing: 0.2),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: dark ? Colors.transparent : Colors.white,
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.onSurface, width: 1.4),
          minimumSize: const Size(48, 52),
          shape: pill,
          textStyle: text.titleSmall,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: dark ? const Color(0xFFF5EDE1) : Ds.red, shape: pill, textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(pill),
          backgroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? (dark ? const Color(0xFFF5EDE1) : Ds.ink) : scheme.surfaceContainerLowest),
          foregroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? (dark ? Ds.ink : Colors.white) : scheme.onSurface),
          side: const WidgetStatePropertyAll(BorderSide.none),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ds.rPill), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Ds.rPill), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(Ds.rPill), borderSide: BorderSide(color: scheme.onSurface, width: 1.4)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: Ds.ink),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Ds.ink : null),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        indicatorColor: Ds.blue.withValues(alpha: 0.14),
        labelTextStyle: WidgetStatePropertyAll(text.labelSmall?.copyWith(fontWeight: FontWeight.w600)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: dark ? const Color(0xFF15110E) : Ds.cream,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Ds.rHero + 4))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dark ? const Color(0xFF221C17) : Ds.cream,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rHero)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(shape: pill),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Ds.ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant),
    );
  }
}

List<BoxShadow> softShadow(BuildContext context) => Ds.shadow(context);
