import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'data/hybrid_content_repository.dart';
import 'data/local_content_repository.dart';
import 'services/analytics_service.dart';
import 'services/auth_service.dart';
import 'services/cloud.dart';
import 'services/grandma_service.dart';
import 'services/nutrition_service.dart';
import 'services/photo_check_service.dart';
import 'services/vision_service.dart';
import 'state/allergy_provider.dart';
import 'state/content_provider.dart';
import 'state/cook_session_provider.dart';
import 'state/library_provider.dart';
import 'state/planner_provider.dart';
import 'state/settings_provider.dart';
import 'state/taste_provider.dart';
import 'state/v23_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  await Cloud.init();
  final repo = HybridContentRepository(local: LocalContentRepository());
  final content = ContentProvider(repo);
  await content.init();
  final auth = AuthService(prefs);
  // Quiet anonymous account so saved data can sync; never blocks the app from opening.
  auth.ensureSignedIn().then((_) => repo.probe());

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => SettingsProvider(prefs)),
      ChangeNotifierProvider.value(value: content),
      ChangeNotifierProvider.value(value: auth),
      ChangeNotifierProvider(create: (_) => LibraryProvider(prefs)),
      ChangeNotifierProvider(create: (_) => TasteProvider(prefs)),
      ChangeNotifierProxyProvider<AuthService, PlannerProvider>(
        create: (_) => PlannerProvider(prefs),
        update: (_, a, p) => p!..uid = a.uid,
      ),
      ChangeNotifierProxyProvider<AuthService, AllergyProvider>(
        create: (_) => AllergyProvider(prefs),
        update: (_, a, p) => p!..uid = a.uid,
      ),
      ChangeNotifierProxyProvider<AuthService, CookSessionProvider>(
        create: (_) => CookSessionProvider(prefs)..restore(content.recipe),
        update: (_, a, p) => p!..uid = a.uid,
      ),
      ChangeNotifierProxyProvider<AuthService, FamilyProvider>(
        create: (_) => FamilyProvider(prefs),
        update: (_, a, p) => p!
          ..uid = a.uid
          ..authorName = a.displayName,
      ),
      ChangeNotifierProxyProvider<AuthService, PantryInventoryProvider>(
        create: (_) => PantryInventoryProvider(prefs),
        update: (_, a, p) => p!..uid = a.uid,
      ),
      ChangeNotifierProxyProvider<AuthService, StoreProvider>(
        create: (_) => StoreProvider(prefs),
        update: (_, a, p) => p!..uid = a.uid,
      ),
      ChangeNotifierProxyProvider<AuthService, TasteDnaProvider>(
        create: (_) => TasteDnaProvider(prefs),
        update: (_, a, p) => p!..uid = a.uid,
      ),
      Provider(create: (_) => const GrandmaService()),
      Provider(create: (_) => AnalyticsService()),
      Provider<PhotoCheckService>(create: (_) => const HeuristicPhotoCheckService()),
      Provider<NutritionCalculator>(create: (_) => const TableNutritionCalculator()),
      Provider(create: (_) => VisionService()),
    ],
    child: const IfoodApp(),
  ));
}
