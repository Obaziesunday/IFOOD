import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App-wide preferences: language, where the user lives, theme, onboarding.
class SettingsProvider extends ChangeNotifier {
  SettingsProvider(this._prefs) {
    _lang = _prefs.getString('lang') ?? 'en';
    _location = _prefs.getString('location') ?? 'uk';
    _themeMode = ThemeMode.values.byName(_prefs.getString('themeMode') ?? 'system');
    _onboarded = _prefs.getBool('onboarded') ?? false;
    _cravings = _prefs.getStringList('cravings') ?? const [];
    _countryId = _prefs.getString('countryId');
    _voice = _prefs.getBool('voice') ?? true;
    _chefMode = _prefs.getBool('chefMode') ?? false;
    _autoSwap = _prefs.getBool('autoSwap') ?? true;
    _measurement = _prefs.getString('measurement');
    _alerts = _prefs.getBool('alerts') ?? true;
  }

  String? _measurement;
  late bool _alerts;

  /// null = follow each country's default; else cups / grams / gramsSpoons.
  String? get measurementOverride => _measurement;

  /// Timer + "add ingredient now" sound and vibration.
  bool get alerts => _alerts;

  void setMeasurementOverride(String? v) =>
      _set(() => _measurement = v, () => v == null ? _prefs.remove('measurement') : _prefs.setString('measurement', v));
  void setAlerts(bool v) => _set(() => _alerts = v, () => _prefs.setBool('alerts', v));

  final SharedPreferences _prefs;
  late String _lang;
  late String _location;
  late ThemeMode _themeMode;
  late bool _onboarded;
  late List<String> _cravings;
  String? _countryId;
  late bool _voice;
  late bool _chefMode;
  late bool _autoSwap;

  String get lang => _lang;
  Locale get locale => Locale(_lang);

  /// uk / us / ng / gh / other
  String get location => _location;
  ThemeMode get themeMode => _themeMode;
  bool get onboarded => _onboarded;
  List<String> get cravings => _cravings;

  /// Currently selected country (drives the theme). Null = brand theme.
  String? get countryId => _countryId;
  bool get voice => _voice;
  bool get chefMode => _chefMode;
  bool get autoSwap => _autoSwap;

  /// Location used for swaps: "other" shows UK swaps as the closest reference.
  String get swapLocation => _location == 'other' ? 'uk' : _location;

  void setLang(String v) => _set(() => _lang = v, () => _prefs.setString('lang', v));
  void setLocation(String v) => _set(() => _location = v, () => _prefs.setString('location', v));
  void setThemeMode(ThemeMode v) => _set(() => _themeMode = v, () => _prefs.setString('themeMode', v.name));
  void setCravings(List<String> v) => _set(() => _cravings = v, () => _prefs.setStringList('cravings', v));
  void setVoice(bool v) => _set(() => _voice = v, () => _prefs.setBool('voice', v));
  void setChefMode(bool v) => _set(() => _chefMode = v, () => _prefs.setBool('chefMode', v));
  void setAutoSwap(bool v) => _set(() => _autoSwap = v, () => _prefs.setBool('autoSwap', v));
  void completeOnboarding() => _set(() => _onboarded = true, () => _prefs.setBool('onboarded', true));
  void selectCountry(String? id) {
    if (id == _countryId) return;
    _set(() => _countryId = id, () => id == null ? _prefs.remove('countryId') : _prefs.setString('countryId', id));
  }

  void _set(VoidCallback change, Future<bool> Function() persist) {
    change();
    persist();
    notifyListeners();
  }
}
