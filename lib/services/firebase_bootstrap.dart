import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';

/// Initialises Firebase if this build has been configured (see README → Firebase).
/// Returns false when it hasn't; the app then runs fully on bundled content.
class FirebaseBootstrap {
  static bool ready = false;

  static Future<bool> init() async {
    try {
      final opts = DefaultFirebaseOptions.currentPlatform;
      if (opts != null) {
        await Firebase.initializeApp(options: opts);
      } else if (!kIsWeb) {
        // Android/iOS pick up google-services.json / GoogleService-Info.plist if present.
        await Firebase.initializeApp();
      } else {
        return ready = false;
      }
      return ready = true;
    } catch (e) {
      debugPrint('Firebase not configured, running offline: $e');
      return ready = false;
    }
  }
}
