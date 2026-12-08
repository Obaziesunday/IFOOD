import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// IFOOD's online backend (Supabase): accounts, shared data, file storage and AI functions.
///
/// All app data lives in one table, `docs` (collection + id + JSON data), so the app keeps the
/// same simple "collection / document" model everywhere. Who may read or write what is enforced
/// in the database by Row Level Security — see supabase/schema.sql.
///
/// The publishable key below is meant to ship inside the app (it only allows what those rules allow).
class Cloud {
  static const url = 'https://zaohlonymgbkniysjyui.supabase.co';
  static const publishableKey = 'sb_publishable__d3bfXWG4VA4jvZQv3nFsw_CfemSoH-';

  static bool ready = false;

  /// True once the AI Edge Functions (grandma, vision, assistant) are deployed with a Claude key.
  /// Until then every AI feature uses its built-in on-device fallback.
  static const aiReady = bool.fromEnvironment('IFOOD_AI', defaultValue: false);

  static Future<bool> init() async {
    try {
      await Supabase.initialize(url: url, anonKey: publishableKey);
      return ready = true;
    } catch (e) {
      debugPrint('Cloud not available, running offline: $e');
      return ready = false;
    }
  }

  static SupabaseClient get client => Supabase.instance.client;
  static GoTrueClient get auth => client.auth;
  static User? get user => ready ? auth.currentUser : null;
  static String? get uid => user?.id;

  /// Every visitor gets an (anonymous) account so their data can sync; logging in upgrades it.
  static Future<void> ensureSession() async {
    if (!ready) return;
    try {
      if (auth.currentUser == null) await auth.signInAnonymously();
    } catch (e) {
      debugPrint('Anonymous sign-in failed: $e');
    }
  }

  /// Server-side "now" stand-in for timestamps written by the app.
  static String now() => DateTime.now().toUtc().toIso8601String();

  static String newId() {
    final r = Random.secure();
    return List.generate(20, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[r.nextInt(36)]).join();
  }

  static Object? _plain(Object? v) => switch (v) {
        DateTime d => d.toUtc().toIso8601String(),
        Map m => {for (final e in m.entries) '${e.key}': _plain(e.value)},
        Iterable l => [for (final x in l) _plain(x)],
        _ => v,
      };

  static PostgrestQueryBuilder get _docs => client.from('docs');

  /// Create or replace a document. With [merge], fields are added to what is already stored.
  static Future<void> set(String collection, String id, Map<String, dynamic> data, {bool merge = false}) async {
    if (!ready || uid == null) return;
    var d = data;
    if (merge) d = {...?await get(collection, id), ...data};
    await _docs.upsert({'collection': collection, 'id': id, 'data': _plain(d)});
  }

  /// Add a new document with a random id; returns the id.
  static Future<String?> add(String collection, Map<String, dynamic> data) async {
    if (!ready || uid == null) return null;
    final id = newId();
    await _docs.insert({'collection': collection, 'id': id, 'data': _plain(data)});
    return id;
  }

  static Future<Map<String, dynamic>?> get(String collection, String id) async {
    if (!ready) return null;
    final row = await _docs.select('data').eq('collection', collection).eq('id', id).maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row['data'] as Map);
  }

  static Future<void> delete(String collection, String id) async {
    if (!ready || uid == null) return;
    await _docs.delete().eq('collection', collection).eq('id', id);
  }

  /// One page of a collection. [where] matches top-level fields of the data (as text);
  /// [mine] limits to the signed-in user's documents. Order is by update time unless
  /// [orderBy] names a data field. Pages use limit + offset ([offset] is the cursor).
  static Future<List<({String id, Map<String, dynamic> data})>> query(
    String collection, {
    Map<String, String> where = const {},
    bool mine = false,
    String? orderBy,
    bool descending = true,
    int offset = 0,
    int limit = 20,
  }) async {
    if (!ready) return const [];
    var q = _docs.select('id,data').eq('collection', collection);
    for (final e in where.entries) {
      q = q.eq('data->>${e.key}', e.value);
    }
    if (mine) {
      final u = uid;
      if (u == null) return const [];
      q = q.eq('owner_id', u);
    }
    final rows = await q
        .order(orderBy == null ? 'updated_at' : 'data->>$orderBy', ascending: !descending)
        .range(offset, offset + limit - 1);
    return [for (final r in rows) (id: '${r['id']}', data: Map<String, dynamic>.from(r['data'] as Map))];
  }

  /// Upload a file to private storage under the user's own folder; returns its path.
  static Future<String?> upload(String bucket, String name, Uint8List bytes, {String? contentType}) async {
    if (!ready || uid == null) return null;
    final path = '$uid/$name';
    await client.storage.from(bucket).uploadBinary(path, bytes, fileOptions: FileOptions(contentType: contentType, upsert: true));
    return path;
  }

  /// Calls an Edge Function and reports the HTTP status (data is null when it failed).
  static Future<({Map<String, dynamic>? data, int status})> invoke(String name, Map<String, dynamic> body) async {
    if (!ready) return (data: null, status: 0);
    try {
      final res = await client.functions.invoke(name, body: body);
      final d = res.data;
      return (data: d is Map ? Map<String, dynamic>.from(d) : null, status: res.status);
    } on FunctionException catch (e) {
      final d = e.details;
      return (data: d is Map ? Map<String, dynamic>.from(d) : null, status: e.status);
    } catch (e) {
      debugPrint('Function $name failed: $e');
      return (data: null, status: 0);
    }
  }

  /// Calls an AI function (Supabase Edge Function). Returns null when unavailable.
  static Future<Map<String, dynamic>?> callFunction(String name, Map<String, dynamic> body) async {
    if (!ready || !aiReady) return null;
    try {
      final res = await client.functions.invoke(name, body: body);
      final d = res.data;
      return d is Map ? Map<String, dynamic>.from(d) : null;
    } catch (e) {
      debugPrint('Function $name failed: $e');
      return null;
    }
  }
}
