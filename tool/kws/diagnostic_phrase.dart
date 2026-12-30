import 'dart:math';
import 'dart:typed_data';

String normalizeDiagnostic(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r"[’‘']"), ' ')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

String? diagnosticPhrase(String text) {
  final value = normalizeDiagnostic(text);
  if (RegExp(r'^tulungan (?:nyo|niyo|n yo) (?:ako|ko)$').hasMatch(value)) {
    return 'Tulungan nyo ako';
  }
  return const {
    'help': 'Help',
    'help me': 'Help me',
    'tulong': 'Tulong',
    'guardme help': 'GuardME help',
    'guard me help': 'GuardME help',
  }[value];
}

/// Display-only hypothesis for an isolated Tagalog word. Never score it as a hit.
String? diagnosticSuggestion(String text, String language) =>
    language == 'tl' && normalizeDiagnostic(text) == 'tulum' ? 'Tulong' : null;

/// Reproduce only the old uncalibrated energy window for comparison.
/// No manual finish, gain or trailing padding. The full clip stays intact.
({int start, int end})? legacyBounds(Uint8List pcm) {
  final data = ByteData.sublistView(pcm);
  final levels = <double>[];
  double noise = 0;
  int start = -1, voiced = 0, quiet = 0, reset = 0;
  for (int frame = 0; (frame + 1) * 640 <= pcm.length; frame++) {
    double sum = 0;
    for (int j = frame * 640; j < (frame + 1) * 640; j += 2) {
      final sample = data.getInt16(j, Endian.little);
      sum += sample * sample;
    }
    final level = sqrt(sum / 320);
    levels.add(level);
    if (levels.length > 150) levels.removeAt(0);
    if ((frame + 1) % 10 == 0) {
      noise = (levels.toList()..sort())[levels.length ~/ 6];
    }
    final speech = level >= max(36, 2 * noise);
    if (start < 0) {
      if (frame < 19 || !speech) continue;
      start = max(reset, frame - 16);
    }
    if (speech) {
      voiced++;
      quiet = 0;
    } else {
      quiet++;
    }
    if (quiet >= 34 || frame + 1 - start >= 240) {
      if (voiced >= 7) return (start: start * 640, end: (frame + 1) * 640);
      reset = frame + 1;
      start = -1;
      voiced = quiet = 0;
    }
  }
  return null;
}
