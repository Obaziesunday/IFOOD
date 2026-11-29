import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_bootstrap.dart';

enum AccountMode { none, guest, user }

/// Account + profile. With Firebase configured, Google / Apple / Email are real
/// Firebase Auth sign-ins and the profile syncs to `users/{uid}`. Without Firebase
/// (e.g. the web preview) Email creates a profile that lives on this device only,
/// and Google / Apple report that they need the account service.
class AuthService extends ChangeNotifier {
  AuthService(this._prefs) {
    _mode = AccountMode.values.byName(_prefs.getString('acct_mode') ?? 'none');
    _name = _prefs.getString('acct_name') ?? '';
    _email = _prefs.getString('acct_email') ?? '';
    _method = _prefs.getString('acct_method') ?? '';
    _photo = _prefs.getString('acct_photo');
  }

  final SharedPreferences _prefs;
  late AccountMode _mode;
  late String _name;
  late String _email;
  late String _method;
  String? _photo;

  bool get available => FirebaseBootstrap.ready;
  User? get user => available ? FirebaseAuth.instance.currentUser : null;
  String? get uid => user?.uid ?? (_mode == AccountMode.user ? 'local-${_email.hashCode}' : null);

  AccountMode get mode => _mode;

  /// Has picked Login or Guest on the welcome screen.
  bool get hasChosen => _mode != AccountMode.none;
  bool get isSignedIn => _mode == AccountMode.user;
  bool get isGuest => _mode == AccountMode.guest;
  bool get isGoogle => _method == 'google';
  String get method => _method;
  String get displayName => _name;
  String get email => _email;

  /// Base64 JPEG/PNG of the profile photo, if any.
  String? get photoBase64 => _photo;
  Uint8List? get photoBytes => _photo == null ? null : base64Decode(_photo!);

  Future<void> ensureSignedIn() async {
    if (!available) return;
    try {
      if (FirebaseAuth.instance.currentUser == null) await FirebaseAuth.instance.signInAnonymously();
    } catch (e) {
      debugPrint('Anonymous sign-in failed: $e');
    }
  }

  void continueAsGuest() {
    _mode = AccountMode.guest;
    _prefs.setString('acct_mode', 'guest');
    notifyListeners();
  }

  Future<void> _signedIn({required String method, String? name, String? email}) async {
    _mode = AccountMode.user;
    _method = method;
    if (name != null && name.isNotEmpty) _name = name;
    if (email != null && email.isNotEmpty) _email = email;
    await _prefs.setString('acct_mode', 'user');
    await _prefs.setString('acct_method', method);
    await _prefs.setString('acct_name', _name);
    await _prefs.setString('acct_email', _email);
    _syncRemote();
    notifyListeners();
  }

  /// Returns null on success, or an error key / message.
  Future<String?> signInWithGoogle() => _provider(GoogleAuthProvider(), 'google');

  Future<String?> signInWithApple() => _provider(AppleAuthProvider()..addScope('email')..addScope('name'), 'apple');

  Future<String?> _provider(AuthProvider provider, String method) async {
    if (!available) return 'login_needs_service';
    try {
      final cur = FirebaseAuth.instance.currentUser;
      UserCredential cred;
      if (kIsWeb) {
        cred = cur != null && cur.isAnonymous ? await cur.linkWithPopup(provider) : await FirebaseAuth.instance.signInWithPopup(provider);
      } else {
        cred = cur != null && cur.isAnonymous
            ? await cur.linkWithProvider(provider)
            : await FirebaseAuth.instance.signInWithProvider(provider);
      }
      await _signedIn(method: method, name: cred.user?.displayName, email: cred.user?.email);
      return null;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'credential-already-in-use' && e.credential != null) {
        final c = await FirebaseAuth.instance.signInWithCredential(e.credential!);
        await _signedIn(method: method, name: c.user?.displayName, email: c.user?.email);
        return null;
      }
      return e.message ?? e.code;
    } catch (e) {
      return '$e';
    }
  }

  static String _hash(String email, String password) =>
      sha256.convert(utf8.encode('ifood:${email.toLowerCase()}:$password')).toString();

  /// Email sign-in or sign-up. Returns null on success, or an error key / message.
  Future<String?> signInWithEmail({required String email, required String password, String? name, required bool create}) async {
    final e = email.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) return 'login_bad_email';
    if (password.length < 6) return 'login_short_password';
    if (available) {
      try {
        final auth = FirebaseAuth.instance;
        final cur = auth.currentUser;
        UserCredential cred;
        if (create) {
          final c = EmailAuthProvider.credential(email: e, password: password);
          cred = cur != null && cur.isAnonymous
              ? await cur.linkWithCredential(c)
              : await auth.createUserWithEmailAndPassword(email: e, password: password);
          if (name != null && name.isNotEmpty) await cred.user?.updateDisplayName(name);
        } else {
          cred = await auth.signInWithEmailAndPassword(email: e, password: password);
        }
        await _signedIn(method: 'email', name: name ?? cred.user?.displayName, email: e);
        return null;
      } on FirebaseAuthException catch (err) {
        return switch (err.code) {
          'wrong-password' || 'invalid-credential' || 'user-not-found' => 'login_wrong_password',
          'email-already-in-use' => 'login_email_in_use',
          _ => err.message ?? err.code,
        };
      }
    }
    // Device-only account (no account service connected).
    final key = 'acct_pw_${e.toLowerCase()}';
    final stored = _prefs.getString(key);
    if (create) {
      if (stored != null) return 'login_email_in_use';
      await _prefs.setString(key, _hash(e, password));
    } else if (stored == null) {
      return 'login_no_account';
    } else if (stored != _hash(e, password)) {
      return 'login_wrong_password';
    }
    await _signedIn(method: 'email', name: name, email: e);
    return null;
  }

  void updateProfile({String? name, String? photoBase64, bool removePhoto = false}) {
    if (name != null) {
      _name = name.trim();
      _prefs.setString('acct_name', _name);
    }
    if (removePhoto) {
      _photo = null;
      _prefs.remove('acct_photo');
    } else if (photoBase64 != null) {
      _photo = photoBase64;
      _prefs.setString('acct_photo', photoBase64);
    }
    _syncRemote();
    notifyListeners();
  }

  void _syncRemote([Map<String, Object?> extra = const {}]) {
    final u = user;
    if (!available || u == null || _mode != AccountMode.user) return;
    FirebaseFirestore.instance.collection('users').doc(u.uid).set({
      'name': _name,
      'email': _email,
      'method': _method,
      'photo': _photo,
      ...extra,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)).catchError((_) {});
  }

  void syncPreferences({required String location, required String lang}) =>
      _syncRemote({'location': location, 'language': lang});

  Future<void> signOut() async {
    if (available) {
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {}
    }
    _mode = AccountMode.none;
    _method = '';
    _name = '';
    _email = '';
    _photo = null;
    for (final k in ['acct_mode', 'acct_method', 'acct_name', 'acct_email', 'acct_photo']) {
      await _prefs.remove(k);
    }
    notifyListeners();
    await ensureSignedIn();
  }
}
