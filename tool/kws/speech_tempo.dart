import 'dart:math';
import 'dart:typed_data';

/// Diagnostic playback rate, chosen by the tester. Never infer speaking rate
/// from clip duration, which includes the user's leading and trailing pauses.
enum SpeechTempo {
  original(100, 'Original speed'),
  fastSpeech(85, 'Fast speech · slow to 0.85×'),
  slowSpeech(115, 'Slow speech · speed up to 1.15×');

  const SpeechTempo(this.percent, this.label);
  final int percent;
  final String label;

  int outputSamples(int samples) => (samples * 100 / percent).round();
  bool fits(int samples) =>
      outputSamples(samples) >= 1600 && outputSamples(samples) <= 192000;
}

/// Waveform similarity overlap-add for 16 kHz mono PCM16LE. Keep samples
/// at their original rate within each block to avoid resampling pitch shifts.
/// The first and last blocks anchor both ends. No cropping or energy gate.
Uint8List adjustTempo((Uint8List, SpeechTempo) request) {
  final (pcm, tempo) = request;
  final count = pcm.length ~/ 2;
  if (pcm.length.isOdd ||
      count < 1600 ||
      count > 192000 ||
      !tempo.fits(count)) {
    throw ArgumentError('Input or adjusted duration outside diagnostic bounds');
  }
  if (tempo == SpeechTempo.original) return pcm;
  final data = ByteData.sublistView(pcm);
  final input = Int16List(count);
  for (var i = 0; i < count; i++) {
    input[i] = data.getInt16(i * 2, Endian.little);
  }
  const block = 640, hop = 320, search = 128;
  final size = tempo.outputSamples(count);
  final out = Int16List(size);
  out.setRange(0, block, input);
  final steps = ((size - block) / hop).ceil();
  int previous = 0;
  for (int step = 1; step <= steps; step++) {
    final dest = ((size - block) * step / steps).round();
    final expected = ((count - block) * step / steps).round();
    final overlap = previous + block - dest;
    int start = expected;
    if (step < steps) {
      // Prefer the nominal position on silence and equally good matches.
      double best = double.negativeInfinity;
      final low = max(0, expected - search);
      final high = min(count - block, expected + search);
      for (int offset = low; offset <= high; offset++) {
        int dot = 0, power = 0;
        for (int j = 0; j < overlap; j += 4) {
          final a = out[dest + j], b = input[offset + j];
          dot += a * b;
          power += a * a + b * b;
        }
        final score =
            2 * dot / (power + 1) - (offset - expected).abs() * 0.0001;
        if (score > best) {
          best = score;
          start = offset;
        }
      }
    }
    for (int j = 0; j < overlap; j++) {
      out[dest + j] =
          (out[dest + j] * (overlap - j) + input[start + j] * j) ~/ overlap;
    }
    out.setRange(dest + overlap, dest + block, input, start + overlap);
    previous = dest;
  }
  input.fillRange(0, count, 0);
  if (Endian.host == Endian.little) return out.buffer.asUint8List();
  final result = ByteData(size * 2);
  for (int i = 0; i < size; i++) {
    result.setInt16(i * 2, out[i], Endian.little);
  }
  return result.buffer.asUint8List();
}
