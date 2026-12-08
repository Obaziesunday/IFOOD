import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'allergy_scan_service.dart';
import 'cloud.dart';

/// Result of checking a dish photo someone wants to publish in IFOOD (Grandma / admin / community).
class PhotoVerdict {
  const PhotoVerdict({required this.ok, this.failed = const [], this.aiChecked = false, this.width = 0, this.height = 0});
  final bool ok;

  /// IFOOD photo rule numbers the photo breaks (1 = resolution, 3 = person in shot, ...).
  final List<int> failed;

  /// False when only the automatic size check ran (the AI photo check is not switched on yet).
  final bool aiChecked;
  final int width;
  final int height;

  /// Shown to the person uploading when [ok] is false.
  static const rejectKey = 'photo_not_professional'; // "Image not professional enough. Please upload a clean dish photo."
}

/// The IFOOD photo rules for uploads. Rule 1 (at least 1000 px wide) is checked on the phone;
/// rules 2-7 (blur, people/hands, kitchen/outdoor scene, lighting, text/watermark, wrong dish) by the
/// AI photo check on the server ("photo_quality" in the allergy-scan function) when it is switched on.
class PhotoQuality {
  static const minWidth = 1000;

  static Future<PhotoVerdict> check(Uint8List bytes, {String dish = ''}) async {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return const PhotoVerdict(ok: false, failed: [7]);
    final w = decoded.width, h = decoded.height;
    if (w < minWidth) return PhotoVerdict(ok: false, failed: const [1], width: w, height: h);

    if (!Cloud.ready || AllergyScanService.aiAvailable == false) return PhotoVerdict(ok: true, width: w, height: h);
    final small = await AllergyScanService.shrink(bytes);
    final r = await Cloud.invoke('allergy-scan', {
      'mode': 'photo_quality',
      'imageBase64': base64Encode(small),
      'mediaType': 'image/jpeg',
      'dish': dish,
    }).timeout(const Duration(seconds: 10), onTimeout: () => (data: null, status: 0));
    final d = r.data;
    if (r.status != 200 || d == null || d['professional'] is! bool) {
      if (r.status == 503) AllergyScanService.aiAvailable = false;
      return PhotoVerdict(ok: true, width: w, height: h); // size passed; AI check unavailable
    }
    final failed = [for (final n in (d['failed'] as List? ?? const [])) if (n is num) n.toInt()];
    return PhotoVerdict(ok: d['professional'] == true && failed.isEmpty, failed: failed, aiChecked: true, width: w, height: h);
  }
}
