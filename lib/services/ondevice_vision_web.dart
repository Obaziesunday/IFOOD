import 'dart:convert';
import 'dart:js_interop';

@JS('ifoodVision')
external _IfoodVision? get _vision;

extension type _IfoodVision(JSObject _) implements JSObject {
  external JSPromise<JSString> detectIngredients(JSString dataUrl);
}

/// Runs web/vision/ifood_vision.js (TensorFlow.js COCO-SSD + MobileNet, in the browser).
Future<List<(String, double)>?> detectIngredients(String dataUrl) async {
  final v = _vision;
  if (v == null) return null;
  try {
    final raw = (await v.detectIngredients(dataUrl.toJS).toDart).toDart;
    return (jsonDecode(raw) as List)
        .whereType<Map>()
        .map((m) => ('${m['name']}', ((m['confidence'] as num?) ?? 0).toDouble()))
        .toList();
  } catch (_) {
    return null;
  }
}
