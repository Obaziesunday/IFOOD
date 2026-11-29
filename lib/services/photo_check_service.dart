import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../models/recipe.dart';

enum PhotoVerdict { perfect, needsMoreTime, tooWatery, tooDry, needsMoreColour }

class PhotoFeedback {
  const PhotoFeedback({required this.verdict, required this.fixKey, this.metrics = const {}});
  final PhotoVerdict verdict;

  /// Localization key for the one actionable fix (filled with {dish}).
  final String fixKey;
  final Map<String, double> metrics;
}

class PhotoCheckContext {
  const PhotoCheckContext({required this.recipe, required this.stepIndex, this.timerRemainingFraction});
  final Recipe recipe;
  final int stepIndex;

  /// 0..1 of the current step's timer left, null if no timer.
  final double? timerRemainingFraction;
}

/// Vision hook for Photo Check. Plug a real model in by implementing this.
abstract class PhotoCheckService {
  Future<PhotoFeedback> analyze(Uint8List bytes, PhotoCheckContext ctx);
}

/// MVP: rule-based feedback from simple image statistics (brightness, saturation,
/// "browning" ratio, texture) plus cooking progress. Placeholder for a vision API.
class HeuristicPhotoCheckService implements PhotoCheckService {
  const HeuristicPhotoCheckService();

  @override
  Future<PhotoFeedback> analyze(Uint8List bytes, PhotoCheckContext ctx) async {
    final m = imageMetrics(bytes);
    final verdict = decide(m, ctx);
    return PhotoFeedback(verdict: verdict, fixKey: _fixKey(verdict, ctx.recipe), metrics: m);
  }

  static Map<String, double> imageMetrics(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return const {};
    final small = img.copyResize(decoded, width: 64);
    var n = 0;
    double sumL = 0, sumS = 0, sumL2 = 0, brown = 0, glossy = 0;
    for (final p in small) {
      final r = p.r / 255, g = p.g / 255, b = p.b / 255;
      final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
      final l = (mx + mn) / 2;
      final s = mx == mn ? 0.0 : (l > 0.5 ? (mx - mn) / (2 - mx - mn) : (mx - mn) / (mx + mn));
      sumL += l;
      sumL2 += l * l;
      sumS += s;
      // Warm browned tones: red > green > blue, mid lightness.
      if (r > g && g > b && l > 0.15 && l < 0.6 && s > 0.25) brown++;
      if (l > 0.85 && s < 0.15) glossy++;
      n++;
    }
    final meanL = sumL / n;
    return {
      'lightness': meanL,
      'saturation': sumS / n,
      'contrast': math.sqrt(math.max(0, sumL2 / n - meanL * meanL)),
      'browning': brown / n,
      'glare': glossy / n,
    };
  }

  static PhotoVerdict decide(Map<String, double> m, PhotoCheckContext ctx) {
    final remaining = ctx.timerRemainingFraction;
    if (remaining != null && remaining > 0.35) return PhotoVerdict.needsMoreTime;
    if (m.isEmpty) return PhotoVerdict.perfect;
    final l = m['lightness']!, s = m['saturation']!, c = m['contrast']!, brown = m['browning']!, glare = m['glare']!;
    final wet = {'soup', 'stew', 'drink'}.contains(ctx.recipe.category) || ctx.recipe.tags.contains('soup');
    if (l < 0.2) return PhotoVerdict.tooDry; // very dark: catching / burning
    if (!wet && (glare > 0.18 || (l > 0.62 && c < 0.12))) return PhotoVerdict.tooWatery;
    if (wet && l > 0.72 && s < 0.2) return PhotoVerdict.tooWatery;
    if (s < 0.18 || (brown < 0.08 && ctx.recipe.tags.any((t) => t == 'grill' || t == 'fried' || t == 'baked'))) {
      return PhotoVerdict.needsMoreColour;
    }
    if (!wet && c > 0.3 && l < 0.35) return PhotoVerdict.tooDry;
    return PhotoVerdict.perfect;
  }

  static String _fixKey(PhotoVerdict v, Recipe r) {
    final grill = r.tags.any((t) => t == 'grill' || t == 'fried' || t == 'baked');
    final wet = {'soup', 'stew'}.contains(r.category);
    return switch (v) {
      PhotoVerdict.perfect => 'fix_perfect',
      PhotoVerdict.needsMoreTime => 'fix_more_time',
      PhotoVerdict.tooWatery => wet ? 'fix_watery_stew' : 'fix_watery',
      PhotoVerdict.tooDry => 'fix_dry',
      PhotoVerdict.needsMoreColour => grill ? 'fix_colour_grill' : 'fix_colour',
    };
  }
}
