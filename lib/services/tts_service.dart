import 'package:flutter_tts/flutter_tts.dart';

import '../core/l10n.dart';

/// Reads Cook Mode steps aloud.
class TtsService {
  final FlutterTts _tts = FlutterTts();
  String? _lang;

  Future<void> speak(String text, String appLang) async {
    try {
      if (_lang != appLang) {
        _lang = appLang;
        final loc = languageFor(appLang).ttsLocale;
        final ok = await _tts.isLanguageAvailable(loc);
        await _tts.setLanguage(ok == true ? loc : 'en-GB');
        await _tts.setSpeechRate(0.47);
      }
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
