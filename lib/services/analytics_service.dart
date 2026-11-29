import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/foundation.dart';

import 'firebase_bootstrap.dart';

/// Thin wrapper so screens don't care whether Firebase is configured.
class AnalyticsService {
  FirebaseAnalytics? get _fa => FirebaseBootstrap.ready ? FirebaseAnalytics.instance : null;

  Future<void> log(String name, [Map<String, Object?> params = const {}]) async {
    final clean = <String, Object>{
      for (final e in params.entries)
        if (e.value != null) e.key: e.value is num || e.value is String ? e.value! : '${e.value}',
    };
    if (kDebugMode) debugPrint('[analytics] $name $clean');
    try {
      await _fa?.logEvent(name: name, parameters: clean);
    } catch (_) {}
  }

  Future<void> recipeViewed(String id) => log('recipe_viewed', {'recipe_id': id});
  Future<void> cookStarted(String id, String mode) => log('cook_started', {'recipe_id': id, 'mode': mode});
  Future<void> cookCompleted(String id, String? rating) => log('cook_completed', {'recipe_id': id, 'rating': rating});
  Future<void> planCreated(String id, int day, String meal) =>
      log('plan_created', {'recipe_id': id, 'day': day, 'meal_type': meal});
  Future<void> languageChanged(String lang) => log('language_changed', {'language': lang});
  Future<void> dishSearched(String q, String? country, int results) =>
      log('dish_searched', {'query': q, 'country_id': country, 'results': results});
  Future<void> dishRequested(String name, String country, String type) =>
      log('dish_requested', {'dish_name': name, 'country_id': country, 'type': type});
  Future<void> videoPlayed(String id, String where) => log('video_played', {'recipe_id': id, 'surface': where});
  Future<void> videoCompleted(String id) => log('video_completed', {'recipe_id': id});
}
