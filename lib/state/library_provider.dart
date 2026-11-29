import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/plan.dart';

/// Saved recipes, cooked history and "My Pantry". No caps on any list.
class LibraryProvider extends ChangeNotifier {
  LibraryProvider(this._prefs) {
    _saved = (_prefs.getStringList('saved') ?? const []).toList();
    _myPantry = (_prefs.getStringList('myPantry') ?? const []).toSet();
    _history = (jsonDecode(_prefs.getString('history') ?? '[]') as List)
        .map((e) => CookSessionRecord.fromJson(e as Map))
        .toList();
    _requests = (jsonDecode(_prefs.getString('myRequests') ?? '[]') as List).cast<Map>().map(Map<String, dynamic>.from).toList();
    _saved$ = (jsonDecode(_prefs.getString('moneySaved') ?? '{}') as Map).map((k, v) => MapEntry('$k', (v as num).toDouble()));
    _rescued = _prefs.getInt('dishesRescued') ?? 0;
    _budget = _prefs.getString('budgetPlan') == null ? null : Map<String, dynamic>.from(jsonDecode(_prefs.getString('budgetPlan')!) as Map);
    _fridge = (_prefs.getStringList('fridge') ?? const []).toSet();
  }

  late List<Map<String, dynamic>> _requests;
  late Map<String, double> _saved$;
  late int _rescued;
  Map<String, dynamic>? _budget;
  late Set<String> _fridge;

  // ---- Profile stats ----
  int get dishesCooked => _history.length;
  Set<String> get countriesCooked => _history.map((h) => h.countryId).where((c) => c.isNotEmpty).toSet();
  int get dishesRescued => _rescued;

  /// Money saved per price location (uk/us/ng/gh).
  Map<String, double> get moneySaved => Map.unmodifiable(_saved$);

  /// Taste Passport: first date each country was cooked.
  Map<String, DateTime> get passport {
    final out = <String, DateTime>{};
    for (final h in _history) {
      if (h.countryId.isEmpty) continue;
      final prev = out[h.countryId];
      if (prev == null || h.startTime.isBefore(prev)) out[h.countryId] = h.startTime;
    }
    return out;
  }

  List<Map<String, dynamic>> get requests => List.unmodifiable(_requests.reversed);
  Map<String, dynamic>? get budgetPlan => _budget;
  Set<String> get fridge => Set.unmodifiable(_fridge);

  void addSaving(String location, double amount) {
    if (amount <= 0) return;
    _saved$[location] = (_saved$[location] ?? 0) + amount;
    _prefs.setString('moneySaved', jsonEncode(_saved$));
    notifyListeners();
  }

  void addRescue() {
    _rescued++;
    _prefs.setInt('dishesRescued', _rescued);
    notifyListeners();
  }

  void addRequest({required String dishName, required String countryId, required String type}) {
    _requests.add({'dishName': dishName, 'countryId': countryId, 'type': type, 'at': DateTime.now().toIso8601String()});
    _prefs.setString('myRequests', jsonEncode(_requests));
    notifyListeners();
  }

  void setBudgetPlan(Map<String, dynamic> summary) {
    _budget = summary;
    _prefs.setString('budgetPlan', jsonEncode(summary));
    notifyListeners();
  }

  void setFridge(Set<String> items) {
    _fridge = {...items};
    _prefs.setStringList('fridge', _fridge.toList());
    notifyListeners();
  }

  final SharedPreferences _prefs;
  late List<String> _saved;
  late Set<String> _myPantry;
  late List<CookSessionRecord> _history;

  List<String> get saved => List.unmodifiable(_saved.reversed);
  bool isSaved(String id) => _saved.contains(id);
  List<CookSessionRecord> get history => List.unmodifiable(_history.reversed);

  /// Keys the user already has (pantryId or normalized name) — removed from shopping list.
  Set<String> get myPantry => Set.unmodifiable(_myPantry);

  void toggleSaved(String id) {
    _saved.contains(id) ? _saved.remove(id) : _saved.add(id);
    _prefs.setStringList('saved', _saved);
    notifyListeners();
  }

  void togglePantry(String key) {
    _myPantry.contains(key) ? _myPantry.remove(key) : _myPantry.add(key);
    _prefs.setStringList('myPantry', _myPantry.toList());
    notifyListeners();
  }

  void addHistory(CookSessionRecord r) {
    _history.removeWhere((h) => h.id == r.id);
    _history.add(r);
    _prefs.setString('history', jsonEncode(_history.map((e) => e.toJson()).toList()));
    notifyListeners();
  }
}
