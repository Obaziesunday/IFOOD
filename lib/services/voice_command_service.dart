import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum VoiceCommand { next, back, repeat, pause, resume }

/// Hands-free "Next" / "Back" / "Repeat" for Cook Mode. Keeps re-listening while enabled.
class VoiceCommandService extends ChangeNotifier {
  final SpeechToText _stt = SpeechToText();
  bool _enabled = false;
  bool _available = false;
  void Function(VoiceCommand)? onCommand;

  bool get enabled => _enabled;
  bool get available => _available;

  static const _words = {
    VoiceCommand.next: ['next', 'suivant', 'siguiente', 'próximo', 'proximo', 'next one', 'अगला', 'go on'],
    VoiceCommand.back: ['back', 'previous', 'retour', 'atrás', 'voltar', 'पीछे'],
    VoiceCommand.repeat: ['repeat', 'again', 'répète', 'repite', 'repetir', 'दोहराओ', 'talk am again'],
    VoiceCommand.pause: ['pause', 'stop timer', 'pausa'],
    VoiceCommand.resume: ['resume', 'start timer', 'continue', 'reprendre'],
  };

  static VoiceCommand? parse(String words) {
    final w = words.toLowerCase();
    for (final e in _words.entries) {
      if (e.value.any(w.contains)) return e.key;
    }
    return null;
  }

  Future<bool> toggle() async {
    if (_enabled) {
      _enabled = false;
      await _stt.stop();
      notifyListeners();
      return false;
    }
    try {
      _available = await _stt.initialize(onStatus: (s) {
        if (_enabled && (s == 'done' || s == 'notListening')) _listen();
      }, onError: (_) {
        if (_enabled) Future.delayed(const Duration(seconds: 1), _listen);
      });
    } catch (_) {
      _available = false;
    }
    _enabled = _available;
    if (_enabled) _listen();
    notifyListeners();
    return _enabled;
  }

  void _listen() {
    if (!_enabled || _stt.isListening) return;
    _stt.listen(
      onResult: (r) {
        final cmd = parse(r.recognizedWords);
        if (cmd != null) {
          onCommand?.call(cmd);
          _stt.stop();
        }
      },
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 4),
      listenOptions: SpeechListenOptions(partialResults: true, cancelOnError: false),
    );
  }

  @override
  void dispose() {
    _enabled = false;
    _stt.stop();
    super.dispose();
  }
}
