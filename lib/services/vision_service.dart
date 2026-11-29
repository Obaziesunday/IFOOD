import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '../models/recipe.dart';
import 'firebase_bootstrap.dart';
import 'ondevice_vision_stub.dart' if (dart.library.js_interop) 'ondevice_vision_web.dart' as ondevice;
import 'photo_check_service.dart';

class DetectedIngredient {
  const DetectedIngredient(this.name, this.confidence);
  final String name;

  /// 0..1
  final double confidence;
}

class PotDiagnosis {
  const PotDiagnosis({required this.problem, required this.confidence, required this.evidence, this.evidenceKeys = const []});

  /// One of the Rescue My Dish problems (salty, spicy, watery, thick, burnt, bland, rice_hard, dry).
  final String problem;
  final double confidence;

  /// Free-text evidence (from the cloud model, already in the user's language).
  final List<String> evidence;

  /// Localisation keys + args for on-device evidence.
  final List<(String, Map<String, Object?>)> evidenceKeys;
}

enum VisionSource { cloud, device, none }

/// Photo AI for Fridge To Feast and Rescue My Dish.
/// Order: Claude vision via the `vision` Cloud Function (when Firebase is set up) →
/// on-device TensorFlow.js models (web) → nothing (the UI falls back to manual).
class VisionService {
  VisionSource lastSource = VisionSource.none;

  Future<Map<String, dynamic>?> _cloud(Map<String, Object?> data) async {
    if (!FirebaseBootstrap.ready) return null;
    try {
      final res = await FirebaseFunctions.instance
          .httpsCallable('vision', options: HttpsCallableOptions(timeout: const Duration(seconds: 90)))
          .call(data);
      return Map<String, dynamic>.from(res.data as Map);
    } catch (e) {
      debugPrint('Cloud vision unavailable: $e');
      return null;
    }
  }

  static String _mime(Uint8List b) {
    if (b.length > 4 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
    if (b.length > 12 && b[8] == 0x57 && b[9] == 0x45) return 'image/webp';
    return 'image/jpeg';
  }

  /// Ingredients visible in a fridge / pantry photo, most confident first.
  /// Returns null when no detector is available (offline / unsupported) → manual ticking.
  Future<List<DetectedIngredient>?> detectIngredients(Uint8List bytes) async {
    final mime = _mime(bytes);
    final cloud = await _cloud({'mode': 'fridge', 'imageBase64': base64Encode(bytes), 'mediaType': mime});
    if (cloud != null) {
      lastSource = VisionSource.cloud;
      return _dedupe((cloud['ingredients'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => DetectedIngredient('${m['name']}', ((m['confidence'] as num?) ?? 0).toDouble().clamp(0, 1)))
          .toList());
    }
    final local = await ondevice.detectIngredients('data:$mime;base64,${base64Encode(bytes)}');
    if (local != null) {
      lastSource = VisionSource.device;
      return _dedupe(local.map((e) => DetectedIngredient(e.$1, e.$2)).toList());
    }
    lastSource = VisionSource.none;
    return null;
  }

  static List<DetectedIngredient> _dedupe(List<DetectedIngredient> l) {
    final best = <String, DetectedIngredient>{};
    for (final d in l) {
      if (d.name.trim().isEmpty) continue;
      final k = d.name.trim().toLowerCase();
      if (!best.containsKey(k) || best[k]!.confidence < d.confidence) best[k] = d;
    }
    return best.values.toList()..sort((a, b) => b.confidence.compareTo(a.confidence));
  }

  /// Ranked best guesses for what went wrong in the pot. Always returns something:
  /// the cloud model when available, otherwise on-device image analysis.
  Future<List<PotDiagnosis>> diagnosePot(Uint8List bytes, {Recipe? recipe, String lang = 'en'}) async {
    final cloud = await _cloud({
      'mode': 'rescue',
      'imageBase64': base64Encode(bytes),
      'mediaType': _mime(bytes),
      'dish': recipe?.title,
      'language': lang,
    });
    if (cloud != null) {
      lastSource = VisionSource.cloud;
      final out = (cloud['diagnoses'] as List? ?? const [])
          .whereType<Map>()
          .where((m) => kPotProblems.contains(m['problem']))
          .map((m) => PotDiagnosis(
                problem: '${m['problem']}',
                confidence: ((m['confidence'] as num?) ?? 0).toDouble().clamp(0, 1),
                evidence: (m['evidence'] as List? ?? const []).map((e) => '$e').toList(),
              ))
          .toList()
        ..sort((a, b) => b.confidence.compareTo(a.confidence));
      if (out.isNotEmpty) return out;
    }
    lastSource = VisionSource.device;
    return diagnoseFromMetrics(HeuristicPhotoCheckService.imageMetrics(bytes), recipe: recipe);
  }
}

const kPotProblems = ['salty', 'spicy', 'watery', 'thick', 'burnt', 'bland', 'rice_hard', 'dry'];

/// On-device diagnosis from colour / gloss / texture statistics. Ranked, with
/// confidence and the visual evidence behind each guess.
List<PotDiagnosis> diagnoseFromMetrics(Map<String, double> m, {Recipe? recipe}) {
  if (m.isEmpty) return const [];
  final l = m['lightness']!, s = m['saturation']!, c = m['contrast']!, brown = m['browning']!, glare = m['glare']!;
  int pct(double v) => (v * 100).round();
  final rice = recipe != null && (recipe.category == 'rice' || recipe.tags.contains('rice'));
  final scores = <String, (double, List<(String, Map<String, Object?>)>)>{};
  void add(String p, double score, List<(String, Map<String, Object?>)> ev) {
    if (score <= 0) return;
    scores[p] = (score, ev);
  }

  add('burnt', ((0.32 - l) / 0.2).clamp(0, 1) + (c > 0.28 && l < 0.4 ? 0.3 : 0), [
    ('ev_dark', {'n': pct(l)}),
    if (c > 0.28) ('ev_dark_patches', {}),
  ]);
  add('watery', (glare / 0.15).clamp(0, 1) * 0.8 + (l > 0.6 && s < 0.3 ? 0.4 : 0), [
    if (glare > 0.03) ('ev_glare', {'n': pct(glare)}),
    if (l > 0.6 && s < 0.3) ('ev_pale', {'n': pct(s)}),
  ]);
  final matte = glare < 0.03 && c > 0.2;
  add(rice ? 'rice_hard' : 'dry', (matte ? 0.6 : 0) + ((c - 0.2) / 0.2).clamp(0, 0.4), [
    if (matte) ('ev_matte', {}),
    ('ev_texture', {'n': pct(c)}),
  ]);
  if (!rice) {
    add('thick', (glare < 0.05 && s > 0.3 && c < 0.22 ? 0.5 : 0.1), [('ev_dense', {})]);
  }
  add('bland', ((0.25 - s) / 0.2).clamp(0, 1) * 0.6 + (brown < 0.08 ? 0.2 : 0), [
    ('ev_pale', {'n': pct(s)}),
    if (brown < 0.08) ('ev_no_browning', {}),
  ]);
  // Not visible in a photo — always offered last, at low confidence.
  add('salty', 0.08, [('ev_cant_see_taste', {})]);
  add('spicy', 0.06, [('ev_cant_see_taste', {})]);

  final total = scores.values.fold(0.0, (a, e) => a + e.$1) + 0.35;
  final out = scores.entries
      .map((e) => PotDiagnosis(
            problem: e.key,
            confidence: (e.value.$1 / total).clamp(0.02, 0.9),
            evidence: const [],
            evidenceKeys: e.value.$2,
          ))
      .toList()
    ..sort((a, b) => b.confidence.compareTo(a.confidence));
  return out;
}
