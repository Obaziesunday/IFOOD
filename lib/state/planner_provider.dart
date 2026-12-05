import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/plan.dart';
import '../services/firebase_bootstrap.dart';

DateTime mondayOf(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return day.subtract(Duration(days: day.weekday - 1));
}

String weekKey(DateTime monday) =>
    '${monday.year}-${monday.month.toString().padLeft(2, '0')}-${monday.day.toString().padLeft(2, '0')}';

/// Weekly planner (Mon–Sun × Lunch/Dinner) + shopping list check state.
/// Cached in SharedPreferences, mirrored to Firestore `plans/{uid}_{week}` when signed in.
class PlannerProvider extends ChangeNotifier {
  PlannerProvider(this._prefs) {
    final raw = jsonDecode(_prefs.getString('plans') ?? '{}') as Map;
    raw.forEach((k, v) => _plans['$k'] = (v as List).map((e) => PlannedMeal.fromJson(e as Map)).toList());
    final chk = jsonDecode(_prefs.getString('shopChecked') ?? '{}') as Map;
    chk.forEach((k, v) => _checked['$k'] = (v as List).map((e) => '$e').toSet());
    final mult = jsonDecode(_prefs.getString('shopMult') ?? '{}') as Map;
    mult.forEach((k, v) => _mult['$k'] = (v as Map).map((a, b) => MapEntry('$a', (b as num).toDouble())));
  }

  final SharedPreferences _prefs;
  String? uid;
  DateTime _week = mondayOf(DateTime.now());
  final Map<String, List<PlannedMeal>> _plans = {};
  final Map<String, Set<String>> _checked = {};
  final Map<String, Map<String, double>> _mult = {};

  DateTime get week => _week;
  String get _wk => weekKey(_week);
  List<PlannedMeal> get meals => List.unmodifiable(_plans[_wk] ?? const []);
  Set<String> get checked => _checked[_wk] ?? const {};
  Map<String, double> get multipliers => _mult[_wk] ?? const {};

  PlannedMeal? slot(int day, MealType t) {
    for (final m in meals) {
      if (m.day == day && m.mealType == t) return m;
    }
    return null;
  }

  void shiftWeek(int delta) {
    _week = _week.add(Duration(days: 7 * delta));
    notifyListeners();
  }

  void goToWeek(DateTime d) {
    _week = mondayOf(d);
    notifyListeners();
  }

  void setMeal(int day, MealType t, String recipeId, {DateTime? week, int? servings}) {
    final wk = weekKey(week ?? _week);
    final list = _plans.putIfAbsent(wk, () => []);
    list.removeWhere((m) => m.day == day && m.mealType == t);
    list.add(PlannedMeal(day: day, mealType: t, recipeId: recipeId, servings: servings));
    _persist(wk);
  }

  /// Replaces this week's plan (used by Eat On A Budget).
  void replaceWeek(List<PlannedMeal> meals) {
    _plans[_wk] = [...meals];
    _checked.remove(_wk);
    _mult.remove(_wk);
    _persist(_wk);
  }

  void removeMeal(int day, MealType t) {
    _plans[_wk]?.removeWhere((m) => m.day == day && m.mealType == t);
    _persist(_wk);
  }

  // ---- Extra items (Fridge-to-Plate "Add missing to shopping list"); never duplicated.
  List<Map<String, dynamic>> get extras =>
      (jsonDecode(_prefs.getString('shopExtras') ?? '[]') as List).whereType<Map>().map(Map<String, dynamic>.from).toList();

  /// Adds items not already on the list; returns how many were new.
  int addExtras(List<(String name, double amount, String unit)> items, {String from = ''}) {
    final list = extras;
    String k(String n) => n.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    final have = list.map((e) => k('${e['name']}')).toSet();
    var added = 0;
    for (final (name, amount, unit) in items) {
      if (have.add(k(name))) {
        list.add({'name': name, 'amount': amount, 'unit': unit, 'from': from});
        added++;
      }
    }
    _prefs.setString('shopExtras', jsonEncode(list));
    notifyListeners();
    return added;
  }

  void removeExtra(String name) {
    _prefs.setString('shopExtras', jsonEncode(extras..removeWhere((e) => e['name'] == name)));
    notifyListeners();
  }

  void clearWeek() {
    _plans.remove(_wk);
    _checked.remove(_wk);
    _mult.remove(_wk);
    _persist(_wk);
  }

  void toggleChecked(String key) {
    final s = _checked.putIfAbsent(_wk, () => {});
    s.contains(key) ? s.remove(key) : s.add(key);
    _persist(_wk);
  }

  void adjust(String key, double delta) {
    final m = _mult.putIfAbsent(_wk, () => {});
    m[key] = ((m[key] ?? 1) + delta).clamp(0.5, 10);
    _persist(_wk);
  }

  void _persist(String wk) {
    _prefs.setString('plans', jsonEncode(_plans.map((k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()))));
    _prefs.setString('shopChecked', jsonEncode(_checked.map((k, v) => MapEntry(k, v.toList()))));
    _prefs.setString('shopMult', jsonEncode(_mult));
    notifyListeners();
    if (FirebaseBootstrap.ready && uid != null) {
      FirebaseFirestore.instance.collection('plans').doc('${uid}_$wk').set({
        'userId': uid,
        'weekStart': wk,
        'meals': (_plans[wk] ?? const []).map((e) => e.toJson()).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      }).catchError((_) {});
    }
  }
}
