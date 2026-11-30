/// Non-web builds: no on-device detector bundled (cloud or manual instead).
Future<List<(String, double)>?> detectIngredients(String dataUrl) async => null;

/// Dish recognition from a photo: [(dish, confidence)].
Future<List<(String, double)>?> classifyDish(String dataUrl) async => null;
