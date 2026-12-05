import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// The soft chime played when a week's habit grid completes
/// (PRODUCT-SPEC "One small delight a day"). The sound is
/// `assets/sounds/week_complete.wav`, made by `scripts/make-chime.py`.
abstract class Chime {
  Future<void> play();
}

/// Plays the bundled asset. The player is created on first use, so nothing
/// touches the audio system until the first completed week. Failures are
/// logged and swallowed: a missing chime must never break a check.
class AssetChime implements Chime {
  static const asset = 'assets/sounds/week_complete.wav';
  AudioPlayer? _player;

  @override
  Future<void> play() async {
    try {
      final p = _player ??= AudioPlayer();
      await p.setAsset(asset);
      await p.seek(Duration.zero);
      await p.play();
    } on Object catch (e) {
      debugPrint('Week chime failed: $e');
    }
  }
}
