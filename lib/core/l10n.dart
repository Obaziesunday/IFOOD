import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

class AppLanguage {
  const AppLanguage(this.code, this.nativeName, this.englishName, this.flag, this.ttsLocale);
  final String code;
  final String nativeName;
  final String englishName;
  final String flag;
  final String ttsLocale;
}

/// MVP languages. Add a JSON file in `localization/` and an entry here to add more.
const kLanguages = <AppLanguage>[
  AppLanguage('en', 'English', 'English', '🇬🇧', 'en-GB'),
  AppLanguage('fr', 'Français', 'French', '🇫🇷', 'fr-FR'),
  AppLanguage('es', 'Español', 'Spanish', '🇪🇸', 'es-ES'),
  AppLanguage('pt', 'Português', 'Portuguese', '🇵🇹', 'pt-PT'),
  AppLanguage('pcm', 'Naijá Pidgin', 'Yoruba / Pidgin (Nigeria)', '🇳🇬', 'en-NG'),
  AppLanguage('hi', 'हिन्दी', 'Hindi', '🇮🇳', 'hi-IN'),
];

AppLanguage languageFor(String code) => kLanguages.firstWhere((l) => l.code == code, orElse: () => kLanguages.first);

/// UI strings loaded from `localization/<code>.json`, with English fallback per key.
class AppLocalizations {
  AppLocalizations(this.lang, this._strings, this._fallback);

  final String lang;
  final Map<String, String> _strings;
  final Map<String, String> _fallback;

  static final Map<String, Map<String, String>> _cache = {};

  static AppLocalizations of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations) ??
      AppLocalizations('en', const {}, const {});

  static Future<Map<String, String>> _load(String code) async {
    if (_cache.containsKey(code)) return _cache[code]!;
    try {
      final raw = await rootBundle.loadString('localization/$code.json');
      final map = (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v'));
      return _cache[code] = map;
    } catch (_) {
      return _cache[code] = {};
    }
  }

  static Future<AppLocalizations> load(String code) async {
    final en = await _load('en');
    final cur = code == 'en' ? en : await _load(code);
    return AppLocalizations(code, cur, en);
  }

  /// Translate [key]; `{name}` placeholders are filled from [args].
  String t(String key, [Map<String, Object?> args = const {}]) {
    var s = _strings[key] ?? _fallback[key] ?? key;
    args.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
    return s;
  }

  static const delegate = _AppLocalizationsDelegate();

  static const localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    _FallbackDelegate<MaterialLocalizations>(GlobalMaterialLocalizations.delegate),
    _FallbackDelegate<CupertinoLocalizations>(GlobalCupertinoLocalizations.delegate),
    _FallbackDelegate<WidgetsLocalizations>(GlobalWidgetsLocalizations.delegate),
  ];

  static List<Locale> get supportedLocales => kLanguages.map((l) => Locale(l.code)).toList();
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();
  @override
  bool isSupported(Locale locale) => kLanguages.any((l) => l.code == locale.languageCode);
  @override
  Future<AppLocalizations> load(Locale locale) => AppLocalizations.load(locale.languageCode);
  @override
  bool shouldReload(covariant LocalizationsDelegate<AppLocalizations> old) => false;
}

/// Material/Cupertino have no Pidgin tables; fall back to English for those.
class _FallbackDelegate<T> extends LocalizationsDelegate<T> {
  const _FallbackDelegate(this.inner);
  final LocalizationsDelegate<T> inner;
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<T> load(Locale locale) => inner.load(inner.isSupported(locale) ? locale : const Locale('en'));
  @override
  bool shouldReload(covariant LocalizationsDelegate<T> old) => false;
  @override
  Type get type => T;
}

extension L10nX on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
  String tr(String key, [Map<String, Object?> args = const {}]) => AppLocalizations.of(this).t(key, args);
  String get lang => AppLocalizations.of(this).lang;
}
