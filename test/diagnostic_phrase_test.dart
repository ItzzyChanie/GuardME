import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import '../tool/kws/diagnostic_phrase.dart';

void main() {
  test('Tagalog near match stays separate from exact command scoring', () {
    expect(diagnosticSuggestion('  Tulum! ', 'tl'), 'Tulong');
    expect(diagnosticPhrase('Tulum!'), isNull);
    expect(diagnosticSuggestion('Tulum', 'en'), isNull);
    for (final text in [
      'tulog',
      'kulong',
      'Tulum beach',
      'sa Tulum',
      'tulong',
      '',
    ]) {
      expect(diagnosticSuggestion(text, 'tl'), isNull);
    }
  });

  test('diagnostic vocabulary is exact, including apostrophe variants', () {
    for (final word in [
      "Tulungan nyo'ko",
      "Tulungan n'yo ako",
      "Tulungan niyo ’ko",
      "Tulungan niyo ako",
      "Tulungan nyo ako",
    ]) {
      expect(diagnosticPhrase(word), 'Tulungan nyo ako');
    }
    for (final word in ['Help', 'Help me', 'GuardME help', 'Tulong']) {
      expect(diagnosticPhrase(word), word);
    }
    expect(diagnosticPhrase('GUARD   me, help!'), 'GuardME help');
    for (final word in [
      'help desk',
      'helpful',
      'tulog',
      'kulong',
      'please help me',
      '',
    ]) {
      expect(diagnosticPhrase(word), isNull);
    }
  });

  test(
    'old window comparison leaves full PCM intact and distinguishes a lost word',
    () {
      final pcm = Uint8List(100 * 640);
      expect(legacyBounds(pcm), isNull);
      pcm.fillRange(30 * 640, 40 * 640, 10);
      expect(legacyBounds(pcm), (start: 14 * 640, end: 74 * 640));
      expect(pcm[30 * 640], 10);
      expect(legacyBounds(Uint8List.sublistView(pcm, 0, 45 * 640)), isNull);
    },
  );
}
