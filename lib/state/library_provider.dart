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
