import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

/// Haptic + chime for timers and "Add ingredient NOW" alerts.
class AlertFeedback {
  final AudioPlayer _player = AudioPlayer();

  Future<void> alert() async {
    try {
      await HapticFeedback.heavyImpact();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await HapticFeedback.vibrate();
    } catch (_) {}
    try {
      await _player.stop();
      await _player.play(AssetSource('sounds/alert.wav'));
    } catch (_) {}
  }

  void dispose() => _player.dispose();
}
