import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/text_utils.dart';
import '../data/v23_repository.dart';
import '../models/family_recipe.dart';
import '../models/store.dart';
import '../models/taste_dna.dart';
import '../services/firebase_bootstrap.dart';

/// Base address used in WhatsApp / share links.
String appBaseUrl() {
  if (kIsWeb) {
    final u = Uri.base;
    return '${u.scheme}://${u.authority}${u.path.endsWith('/') ? u.path : u.path.substring(0, u.path.lastIndexOf('/') + 1)}';
  }
  return 'https://obaziesunday.github.io/IFOOD/';
}

String encodeLinkData(Map<String, dynamic> data) => base64Url.encode(utf8.encode(jsonEncode(data))).replaceAll('=', '');

Map<String, dynamic>? decodeLinkData(String s) {
  try {
    final pad = s.padRight((s.length + 3) ~/ 4 * 4, '=');
    return Map<String, dynamic>.from(jsonDecode(utf8.decode(base64Url.decode(pad))) as Map);
  } catch (_) {
    return null;
  }
}

// =============================================================== F12 Grandma Mode

class FamilyProvider extends ChangeNotifier {
  FamilyProvider(SharedPreferences prefs) : repo = FamilyRecipeRepository(prefs) {
    _all = repo.local();
  }

  final FamilyRecipeRepository repo;
  String? uid;
  String authorName = '';
  late List<FamilyRecipe> _all;

  /// Every family recipe on this device (the UI pages through [repo] for long lists).
  List<FamilyRecipe> get all => List.unmodifiable(_all);
  int get verifiedCount => _all.where((r) => r.isVerified).length;
  int count(FamilyPrivacy p) => _all.where((r) => r.privacy == p).length;
  FamilyRecipe? byId(String id) => _all.where((r) => r.id == id).firstOrNull;

  Future<FamilyRecipe> create(StructuredRecipe s, {required String captureId}) async {
    final now = DateTime.now();
    final r = FamilyRecipe(
      id: 'fr${now.millisecondsSinceEpoch}',
      ownerId: uid ?? 'local',
      title: s.title.isEmpty ? 'Family recipe' : s.title,
      countryId: s.countryId,
      ingredients: s.ingredients,
      steps: s.steps,
      story: s.story,
      captureId: captureId,
      authorName: authorName,
      createdAt: now,
    );
    await save(r);
    return r;
  }

  Future<void> save(FamilyRecipe r, {String? versionNote}) async {
    if (versionNote != null) {
      await repo.saveVersion(r, versionNote);
      r.version++;
    }
    r.updatedAt = DateTime.now();
    await repo.save(r);
    _all = repo.local();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    await repo.delete(id);
    _all = repo.local();
    notifyListeners();
  }

  /// WhatsApp-ready approval link. Mum opens it (no app, no login) and taps
  /// ✅ "Yes, that's my recipe" or 🎤 "Change something".
  String approvalLink(FamilyRecipe r) => '${appBaseUrl()}?approve=${encodeLinkData(r.toShareJson())}';

  /// Read-only family share link (privacy: Family).
  String familyLink(FamilyRecipe r) => '${appBaseUrl()}?family=${encodeLinkData(r.toShareJson())}';

  Future<void> markSent(FamilyRecipe r, String mumName) async {
    r
      ..mumName = mumName
      ..status = FamilyStatus.pending;
    await save(r);
  }

  /// Mum approved (from her reply link, or tapped on this phone).
  Future<bool> approve(String id, String by) async {
    final r = byId(id);
    if (r == null) return false;
    r
      ..status = FamilyStatus.verified
      ..verifiedBy = by.trim().isEmpty ? r.mumName : by.trim()
      ..verifiedAt = DateTime.now()
      ..changeNote = '';
    await save(r);
    return true;
  }

  Future<bool> requestChanges(String id, String note) async {
    final r = byId(id);
    if (r == null) return false;
    r
      ..status = FamilyStatus.changes
      ..changeNote = note;
    await save(r);
    return true;
  }
}

// =============================================================== F13 pantry inventory

class InventoryItem {
  InventoryItem({required this.name, this.qty = 1, this.unit = '', this.expiresAt, DateTime? addedAt}) : addedAt = addedAt ?? DateTime.now();
  final String name;
  double qty;
  String unit;
  DateTime? expiresAt;
  final DateTime addedAt;

  int? daysLeft(DateTime now) => expiresAt == null
      ? null
      : DateTime(expiresAt!.year, expiresAt!.month, expiresAt!.day).difference(DateTime(now.year, now.month, now.day)).inDays;

  Map<String, dynamic> toJson() =>
      {'name': name, 'qty': qty, 'unit': unit, 'expiresAt': expiresAt?.toIso8601String(), 'addedAt': addedAt.toIso8601String()};
  factory InventoryItem.fromJson(Map j) => InventoryItem(
        name: '${j['name']}',
        qty: (j['qty'] as num?)?.toDouble() ?? 1,
        unit: '${j['unit'] ?? ''}',
        expiresAt: j['expiresAt'] == null ? null : DateTime.tryParse('${j['expiresAt']}'),
        addedAt: DateTime.tryParse('${j['addedAt']}'),
      );
}

/// What's in the fridge right now (pantry_inventory/{uid}/items), with quantities and expiry.
class PantryInventoryProvider extends ChangeNotifier {
  PantryInventoryProvider(this._prefs) {
    _items = (jsonDecode(_prefs.getString('pantry_inventory') ?? '[]') as List).whereType<Map>().map(InventoryItem.fromJson).toList();
  }
  final SharedPreferences _prefs;
  String? uid;
  late List<InventoryItem> _items;

  List<InventoryItem> get items => List.unmodifiable(_items);
  Set<String> get names => _items.map((e) => e.name).toSet();
  bool has(String name) => _items.any((e) => normalize(e.name) == normalize(name));

  /// Items expiring within [days] days, soonest first.
  List<InventoryItem> expiring({int days = 2}) {
    final now = DateTime.now();
    return _items.where((e) => (e.daysLeft(now) ?? 99) <= days).toList()
      ..sort((a, b) => a.expiresAt!.compareTo(b.expiresAt!));
  }

  void add(String name, {double qty = 1, String unit = '', DateTime? expiresAt}) {
    if (name.trim().isEmpty || has(name)) return;
    _items.add(InventoryItem(name: name.trim(), qty: qty, unit: unit, expiresAt: expiresAt));
    _save();
  }

  void addAll(Iterable<String> names) {
    for (final n in names) {
      if (n.trim().isNotEmpty && !has(n)) _items.add(InventoryItem(name: n.trim()));
    }
    _save();
  }

  void remove(String name) {
    _items.removeWhere((e) => normalize(e.name) == normalize(name));
    _save();
  }

  void update(String name, {double? qty, String? unit, DateTime? expiresAt, bool clearExpiry = false}) {
    for (final e in _items) {
      if (normalize(e.name) == normalize(name)) {
        if (qty != null) e.qty = qty;
        if (unit != null) e.unit = unit;
        if (expiresAt != null || clearExpiry) e.expiresAt = expiresAt;
      }
    }
    _save();
  }

  void clear() {
    _items.clear();
    _save();
  }

  /// Restore from a Taste Passport backup.
  void restore(List items) {
    _items = items.whereType<Map>().map(InventoryItem.fromJson).toList();
    _save();
  }

  void _save() {
    _prefs.setString('pantry_inventory', jsonEncode(_items.map((e) => e.toJson()).toList()));
    if (FirebaseBootstrap.ready && uid != null && !uid!.startsWith('local-')) {
      FirebaseFirestore.instance.collection('pantry_inventory').doc(uid).set({
        'items': _items.map((e) => e.toJson()).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      }).catchError((_) {});
    }
    notifyListeners();
  }

  /// fridge_scans: what a photo / manual scan found (for improving detection).
  void logScan(String source, List<String> detected) {
    if (!FirebaseBootstrap.ready || uid == null) return;
    FirebaseFirestore.instance.collection('fridge_scans').add({
      'userId': uid,
      'source': source,
      'detected': detected,
      'createdAt': FieldValue.serverTimestamp(),
    }).catchError((_) => FirebaseFirestore.instance.collection('fridge_scans').doc());
  }
}

// =============================================================== F14 stores

class StoreProvider extends ChangeNotifier {
  StoreProvider(this._prefs) : repo = StoreRepository(_prefs) {
    _favs = (_prefs.getStringList('fav_stores') ?? const []).toSet();
    _city = _prefs.getString('city') ?? '';
    repo.all().then((s) {
      _stores = s;
      notifyListeners();
    }).catchError((_) {});
  }

  final SharedPreferences _prefs;
  final StoreRepository repo;
  String? uid;
  List<Store> _stores = const [];
  late Set<String> _favs;
  late String _city;

  List<Store> get stores => _stores;
  String get city => _city;
  Set<String> get favourites => Set.unmodifiable(_favs);
  bool isFav(String id) => _favs.contains(id);
  Store? byId(String id) => _stores.where((s) => s.id == id).firstOrNull;
  List<String> get cities => {for (final s in _stores) s.city}.toList()..sort();

  void setCity(String c) {
    _city = c;
    _prefs.setString('city', c);
    notifyListeners();
  }

  void toggleFav(String id) {
    _favs.contains(id) ? _favs.remove(id) : _favs.add(id);
    _prefs.setStringList('fav_stores', _favs.toList());
    notifyListeners();
  }

  void restoreFavs(Iterable<String> ids) {
    _favs = ids.toSet();
    _prefs.setStringList('fav_stores', _favs.toList());
    notifyListeners();
  }

  int storesIn(String city) => _stores.where((s) => s.city.toLowerCase() == city.toLowerCase()).length;

  /// Distance from the cook's city centre, km (null when we don't know where they are).
  double? distanceTo(Store s) {
    final me = kCityCentres[_city.toLowerCase()];
    final p = storePosition(s);
    if (me == null || p == null) return null;
    return distanceKm(me.$1, me.$2, p.$1, p.$2);
  }

  /// Is this shop known to sell [ingredient]? 2 = listed, 1 = its kind of shop usually does, 0 = unknown.
  static int sells(Store s, String ingredient) {
    final n = normalize(ingredient);
    if (n.isEmpty) return 1;
    if (s.carries.any((c) => normalize(c) == n || n.contains(normalize(c)) || normalize(c).contains(n))) return 2;
    const african = ['scotch bonnet', 'palm oil', 'egusi', 'ogbono', 'yam', 'plantain', 'garri', 'stockfish', 'crayfish', 'locust', 'iru', 'fufu', 'cassava', 'suya', 'jollof', 'pepper soup', 'uziza', 'ugu', 'bitter leaf', 'dried fish', 'smoked fish', 'black eyed', 'black-eyed', 'beans', 'maggi', 'okra', 'cocoyam', 'semolina', 'amala', 'pounded yam', 'goat'];
    const caribbean = ['scotch bonnet', 'plantain', 'ackee', 'saltfish', 'callaloo', 'jerk', 'pimento', 'yam', 'dasheen', 'breadfruit', 'coconut', 'thyme', 'goat'];
    final african$ = african.any(n.contains);
    final carib$ = caribbean.any(n.contains);
    return switch (s.type) {
      'african_grocer' => african$ ? 1 : 0,
      'caribbean_grocer' => carib$ || african$ ? 1 : 0,
      'international_market' || 'open_market' => 1,
      'supermarket' => african$ && s.country != 'nigeria' ? 0 : 1,
      _ => 0,
    };
  }
}

// =============================================================== F15 Taste DNA + telemetry

class TasteDnaProvider extends ChangeNotifier {
  TasteDnaProvider(this._prefs) {
    final raw = _prefs.getString('taste_dna');
    _dna = raw == null ? TasteDna.defaults : TasteDna.fromJson(jsonDecode(raw) as Map);
    _insights = (jsonDecode(_prefs.getString('cook_insights') ?? '{}') as Map)
        .map((k, v) => MapEntry('$k', RecipeInsight.fromJson(v as Map)));
    _yourVersion = _prefs.getBool('your_version') ?? true;
  }

  final SharedPreferences _prefs;
  String? uid;
  late TasteDna _dna;
  late Map<String, RecipeInsight> _insights;
  late bool _yourVersion;

  TasteDna get dna => _dna;
  bool get yourVersion => _yourVersion;
  RecipeInsight? insight(String recipeId) => _insights[recipeId];

  void setYourVersion(bool v) {
    _yourVersion = v;
    _prefs.setBool('your_version', v);
    notifyListeners();
  }

  void learn({required double spiceFeel, required double saltFeel, required int thickFeel, int swaps = 0, String? stove}) {
    _dna = _dna.learn(spiceFeel: spiceFeel, saltFeel: saltFeel, thickFeel: thickFeel, swaps: swaps, stove: stove);
    _save();
  }

  void restore(Map j) {
    _dna = TasteDna.fromJson(j);
    _save();
  }

  /// Folds one cook's telemetry into what we know about the recipe.
  void recordTelemetry(String recipeId, List<CookTelemetry> events) {
    final prev = _insights[recipeId] ?? const RecipeInsight();
    final confusing = {...prev.confusingSteps};
    final ext = {...prev.timerExtensions};
    final sec = {...prev.extraSec};
    for (final e in events) {
      if (e.type == 'step_paused' && (e.value ?? 0) >= 120) confusing.add(e.step);
      if (e.type == 'timer_extended') {
        ext[e.step] = (ext[e.step] ?? 0) + 1;
        sec[e.step] = (sec[e.step] ?? 0) + (e.value ?? 60);
      }
    }
    _insights[recipeId] = RecipeInsight(confusingSteps: confusing, timerExtensions: ext, extraSec: sec);
    _prefs.setString('cook_insights', jsonEncode(_insights.map((k, v) => MapEntry(k, v.toJson()))));
    notifyListeners();
  }

  void _save() {
    _prefs.setString('taste_dna', jsonEncode(_dna.toJson()));
    if (FirebaseBootstrap.ready && uid != null && !uid!.startsWith('local-')) {
      FirebaseFirestore.instance.collection('taste_profiles').doc(uid).set({..._dna.toJson(), 'updatedAt': FieldValue.serverTimestamp()}).catchError((_) {});
    }
    notifyListeners();
  }
}

/// One silent Cook Mode event: step_started, step_paused, timer_extended, step_skipped, ingredient_swapped.
class CookTelemetry {
  const CookTelemetry(this.type, this.step, this.at, {this.value, this.detail});
  final String type;
  final int step;
  final DateTime at;

  /// Pause length (sec) for step_paused, seconds added for timer_extended.
  final int? value;
  final String? detail;

  Map<String, dynamic> toJson() => {'type': type, 'step': step, 'at': at.toIso8601String(), 'value': ?value, 'detail': ?detail};
}
