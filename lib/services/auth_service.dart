import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'firebase_bootstrap.dart';

/// Anonymous sign-in on launch, optional upgrade to Google.
class AuthService extends ChangeNotifier {
  User? get user => FirebaseBootstrap.ready ? FirebaseAuth.instance.currentUser : null;
  String? get uid => user?.uid;
  bool get available => FirebaseBootstrap.ready;
  bool get isGoogle => user?.providerData.any((p) => p.providerId == 'google.com') ?? false;
  String get displayName => user?.displayName ?? '';

  Future<void> ensureSignedIn() async {
    if (!available) return;
    try {
      if (FirebaseAuth.instance.currentUser == null) await FirebaseAuth.instance.signInAnonymously();
      notifyListeners();
    } catch (e) {
      debugPrint('Anonymous sign-in failed: $e');
    }
  }

  /// Links the anonymous account to Google so saved data carries over.
  Future<String?> signInWithGoogle() async {
    if (!available) return 'firebase_not_configured';
    final provider = GoogleAuthProvider();
    try {
      final cur = FirebaseAuth.instance.currentUser;
      if (kIsWeb) {
        if (cur != null && cur.isAnonymous) {
          await cur.linkWithPopup(provider);
        } else {
          await FirebaseAuth.instance.signInWithPopup(provider);
        }
      } else {
        if (cur != null && cur.isAnonymous) {
          await cur.linkWithProvider(provider);
        } else {
          await FirebaseAuth.instance.signInWithProvider(provider);
        }
      }
      notifyListeners();
      return null;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'credential-already-in-use' && e.credential != null) {
        await FirebaseAuth.instance.signInWithCredential(e.credential!);
        notifyListeners();
        return null;
      }
      return e.message ?? e.code;
    } catch (e) {
      return '$e';
    }
  }

  Future<void> signOut() async {
    if (!available) return;
    await FirebaseAuth.instance.signOut();
    await ensureSignedIn();
  }
}
