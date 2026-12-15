import 'dart:typed_data';

/// Detects the end of a turn in mono, little-endian PCM16 at 16 kHz.
class SpeechEndDetector {
  static const _windowSamples = 320;
  static const _speechWindows = 14;
  static const _silenceWindows = 85;
  int _samples = 0, _energy = 0, _speech = 0, _silence = 0;
  int? _lowByte;
  bool hasSpeech = false;
  bool ended = false;
  double _noise = 100;

  void add(Uint8List pcm) {
    for (final byte in pcm) {
      if (ended) return;
      final low = _lowByte;
      if (low == null) {
        _lowByte = byte;
        continue;
      }
      _lowByte = null;
      final unsigned = low | (byte << 8);
      final sample = unsigned < 32768 ? unsigned : unsigned - 65536;
      _energy += sample * sample;
      if (++_samples < _windowSamples) continue;

      final meanPower = _energy / _windowSamples;
      final threshold = (_noise * 3).clamp(300.0, 2500.0);
      if (meanPower >= threshold * threshold) {
        _speech++;
        if (_speech >= _speechWindows) hasSpeech = true;
        _silence = 0;
      } else {
        if (!hasSpeech && meanPower < 250000) {
          // Track quieter background without incorporating the learner's speech.
          final noiseLevel = meanPower <= 10000 ? 100 : 300;
          _noise = _noise * .95 + noiseLevel * .05;
        }
        if (!hasSpeech) {
          _speech = 0;
        } else if (++_silence >= _silenceWindows) {
          ended = true;
        }
      }
      _energy = 0;
      _samples = 0;
    }
  }
}
