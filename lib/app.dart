import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/l10n.dart';
import 'core/theme.dart';
import 'screens/splash_screen.dart';
import 'state/content_provider.dart';
import 'state/settings_provider.dart';

class IfoodApp extends StatelessWidget {
  const IfoodApp({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>();
    final country = context.watch<ContentProvider>().country(s.countryId);
    return MaterialApp(
      title: 'IFOOD',
      debugShowCheckedModeBanner: false,
      // Changing locale rebuilds every Localizations dependant: instant, no restart.
      locale: s.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      themeMode: s.themeMode,
      theme: AppTheme.build(brightness: Brightness.light, country: country),
      darkTheme: AppTheme.build(brightness: Brightness.dark, country: country),
      themeAnimationDuration: const Duration(milliseconds: 350),
      home: const SplashScreen(),
    );
  }
}
