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
    final scheme = ColorScheme.fromSeed(seedColor: Ds.blue, brightness: brightness).copyWith(
      primary: dark ? Ds.blueLight : Ds.blue,
      onPrimary: Colors.white,
      secondary: dark ? Ds.blueLight : Ds.navy,
      onSecondary: Colors.white,
      tertiary: Ds.blueLight,
      surface: dark ? const Color(0xFF121A2B) : Ds.bg,
      onSurface: dark ? const Color(0xFFEFF3FA) : Ds.navy,
      onSurfaceVariant: dark ? const Color(0xFFA9B4C7) : Ds.grey,
      surfaceContainerLowest: dark ? const Color(0xFF1B2539) : Colors.white,
      surfaceContainerLow: dark ? const Color(0xFF222D44) : const Color(0xFFF0F5FC),
      surfaceContainer: dark ? const Color(0xFF28344D) : const Color(0xFFE8EFF9),
      outlineVariant: dark ? const Color(0xFF34415C) : Ds.line,
      error: Ds.badgeRed,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: brightness, fontFamily: 'Inter');
    final tt = base.textTheme.apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
    TextStyle? h(TextStyle? s, FontWeight w) => s?.copyWith(fontFamily: 'Poppins', fontWeight: w, letterSpacing: -0.3);
    final text = tt.copyWith(
      displayLarge: h(tt.displayLarge, FontWeight.w700),
      displayMedium: h(tt.displayMedium, FontWeight.w700),
      displaySmall: h(tt.displaySmall, FontWeight.w700),
      headlineLarge: h(tt.headlineLarge, FontWeight.w700),
      headlineMedium: h(tt.headlineMedium, FontWeight.w700),
      headlineSmall: h(tt.headlineSmall, FontWeight.w700),
      titleLarge: h(tt.titleLarge, FontWeight.w700),
      titleMedium: h(tt.titleMedium, FontWeight.w600),
      titleSmall: h(tt.titleSmall, FontWeight.w600),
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
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: dark ? 0 : 3,
        shadowColor: Ds.navy.withValues(alpha: 0.18),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
        clipBehavior: Clip.antiAlias,
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: const StadiumBorder(),
        side: BorderSide(color: scheme.outlineVariant),
        backgroundColor: scheme.surfaceContainerLowest,
        selectedColor: Ds.blue.withValues(alpha: dark ? 0.35 : 0.12),
        checkmarkColor: dark ? Colors.white : Ds.blue,
        labelStyle: text.labelLarge?.copyWith(color: scheme.onSurface),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: dark ? Ds.blue : Ds.navy,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 52),
          shape: pill,
          textStyle: text.titleSmall?.copyWith(letterSpacing: 0.2),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: scheme.surfaceContainerLowest,
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outlineVariant),
          minimumSize: const Size(48, 52),
          shape: pill,
          textStyle: text.titleSmall,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: dark ? Ds.blueLight : Ds.blue, shape: pill, textStyle: text.labelLarge),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(pill),
          backgroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? Ds.blue.withValues(alpha: 0.14) : scheme.surfaceContainerLowest),
          side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ds.rPill), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(Ds.rPill), borderSide: BorderSide(color: scheme.outlineVariant)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(Ds.rPill), borderSide: const BorderSide(color: Ds.blue, width: 1.6)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: Ds.blue),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Ds.blue : null),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        indicatorColor: Ds.blue.withValues(alpha: 0.14),
        labelTextStyle: WidgetStatePropertyAll(text.labelSmall?.copyWith(fontWeight: FontWeight.w600)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: dark ? const Color(0xFF121A2B) : Colors.white,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Ds.rHero + 4))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dark ? const Color(0xFF1B2539) : Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rHero)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(shape: pill),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Ds.navy,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant),
    );
  }
}

List<BoxShadow> softShadow(BuildContext context) => Ds.shadow(context);
