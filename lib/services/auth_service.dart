import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud.dart';

enum AccountMode { none, guest, user }

/// Account + profile, backed by Supabase Auth. Every visitor quietly gets an anonymous
/// account (so saved data can sync); Email sign-up creates a real account (confirmed by
/// an email link) and the profile syncs to `users/{uid}`. If the backend can't be reached,
/// Email falls back to a profile that lives on this device only.
/// Google / Apple sign-in need provider keys set up in Supabase first ([oauthReady]).
class AuthService extends ChangeNotifier {
  AuthService(this._prefs) {
    _mode = AccountMode.values.byName(_prefs.getString('acct_mode') ?? 'none');
    _name = _prefs.getString('acct_name') ?? '';
    _email = _prefs.getString('acct_email') ?? '';
    _method = _prefs.getString('acct_method') ?? '';
    _photo = _prefs.getString('acct_photo');
    if (Cloud.ready) {
      // Session changes (anonymous start, email-link confirmation, sign-out) refresh every
      // screen that depends on the account id.
      Cloud.auth.onAuthStateChange.listen((_) {
        adoptCloudSession();
        notifyListeners();
      }, onError: (_) {});
    }
  }

  final SharedPreferences _prefs;
  late AccountMode _mode;
  late String _name;
  late String _email;
  late String _method;
  String? _photo;

  bool get available => Cloud.ready;

  /// Google / Apple buttons appear once those providers are configured in Supabase.
  static const oauthReady = bool.fromEnvironment('IFOOD_OAUTH', defaultValue: false);
  User? get user => Cloud.user;
  String? get uid => user?.id ?? (_mode == AccountMode.user ? 'local-${_email.hashCode}' : null);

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

  Future<void> ensureSignedIn() => Cloud.ensureSession();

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
  Future<String?> signInWithGoogle() => _provider(OAuthProvider.google, 'google');

  Future<String?> signInWithApple() => _provider(OAuthProvider.apple, 'apple');

  Future<String?> _provider(OAuthProvider provider, String method) async {
    if (!available || !oauthReady) return 'login_needs_service';
    try {
      // On the web this leaves the page and comes back signed in.
      await Cloud.auth.signInWithOAuth(provider, redirectTo: kIsWeb ? Uri.base.toString() : null);
      _pendingMethod = method;
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (e) {
      return '$e';
    }
  }

  String? _pendingMethod;

  static String _hash(String email, String password) =>
      sha256.convert(utf8.encode('ifood:${email.toLowerCase()}:$password')).toString();

  /// Email sign-in or sign-up. Returns null on success, or an error key / message.
  Future<String?> signInWithEmail({required String email, required String password, String? name, required bool create}) async {
    final e = email.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) return 'login_bad_email';
    if (password.length < 6) return 'login_short_password';
    if (available) {
      try {
        if (create) {
          final res = await Cloud.auth.signUp(
            email: e,
            password: password,
            data: {if (name != null && name.isNotEmpty) 'name': name},
            emailRedirectTo: kIsWeb ? Uri.base.replace(query: '', fragment: '').toString() : null,
          );
          // Supabase answers an already-registered address with a user that has no identities.
          if (res.user != null && (res.user!.identities ?? const []).isEmpty) return 'login_email_in_use';
          if (res.session == null) {
            // Confirmation email sent: they finish by tapping the link, then logging in.
            if (name != null && name.isNotEmpty) await _prefs.setString('acct_name', name);
            return 'login_confirm_email';
          }
        } else {
          await Cloud.auth.signInWithPassword(email: e, password: password);
        }
        final meta = '${Cloud.user?.userMetadata?['name'] ?? ''}'.trim();
        await _signedIn(method: 'email', name: name ?? (meta.isNotEmpty ? meta : _prefs.getString('acct_name')), email: e);
        return null;
      } on AuthException catch (err) {
        final m = err.message.toLowerCase();
        if (m.contains('not confirmed')) return 'login_confirm_first';
        if (m.contains('invalid login') || m.contains('invalid credentials')) return 'login_wrong_password';
        if (m.contains('already registered') || m.contains('already been registered')) return 'login_email_in_use';
        if (m.contains('rate limit')) return 'login_rate_limited';
        return err.message;
      } catch (err) {
        debugPrint('Email sign-in failed, using device-only account: $err');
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
    Cloud.set('users', u.id, {
      'name': _name,
      'email': _email,
      'method': _method,
      'photo': _photo,
      ...extra,
      'updatedAt': Cloud.now(),
    }, merge: true).catchError((_) {});
    if (!u.isAnonymous && _name.isNotEmpty && u.userMetadata?['name'] != _name) {
      Cloud.auth.updateUser(UserAttributes(data: {'name': _name})).then((_) {}, onError: (_) {});
    }
  }

  /// After an Email confirmation link or a Google / Apple redirect, pick up the real account.
  void adoptCloudSession() {
    final u = Cloud.user;
    if (u == null || u.isAnonymous || _mode == AccountMode.user) return;
    final provider = '${u.appMetadata['provider'] ?? 'email'}';
    _signedIn(
      method: _pendingMethod ?? (provider == 'email' ? 'email' : provider),
      name: '${u.userMetadata?['name'] ?? u.userMetadata?['full_name'] ?? _prefs.getString('acct_name') ?? ''}',
      email: u.email,
    );
  }

  void syncPreferences({required String location, required String lang}) =>
      _syncRemote({'location': location, 'language': lang});

  Future<void> signOut() async {
    if (available) {
      try {
        await Cloud.auth.signOut();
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
