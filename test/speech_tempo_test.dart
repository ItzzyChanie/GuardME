import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import '../tool/kws/speech_tempo.dart';

void main() {
  test(
    'original is unchanged and adjusted copies retain endpoints and pitch',
    () {
      final pcm = ByteData(32000);
      for (int i = 0; i < 16000; i++) {
        pcm.setInt16(
          i * 2,
          (16000 * sin(2 * pi * 200 * i / 16000)).round(),
          Endian.little,
        );
      }
      final original = pcm.buffer.asUint8List();
      final saved = Uint8List.fromList(original);
      for (final tempo in SpeechTempo.values) {
        final bytes = adjustTempo((original, tempo));
        final output = ByteData.sublistView(bytes);
        final count = bytes.length ~/ 2;
        expect(count, tempo.outputSamples(16000));
        expect(bytes.take(32), saved.take(32));
        expect(bytes.skip(bytes.length - 32), saved.skip(saved.length - 32));
        int crossings = 0;
        for (int i = 2; i < bytes.length; i += 2) {
          if (output.getInt16(i - 2, Endian.little) <= 0 &&
              output.getInt16(i, Endian.little) > 0) {
            crossings++;
          }
        }
        expect(crossings * 16000 / count, closeTo(200, 3));
        expect(original, saved);
      }
    },
  );
  test(
    'silence stays silent and oversized or undersized clips are never cut',
    () {
      for (final tempo in SpeechTempo.values) {
        expect(adjustTempo((Uint8List(6400), tempo)), everyElement(0));
      }
      expect(
        () => adjustTempo((Uint8List(384000), SpeechTempo.fastSpeech)),
        throwsArgumentError,
      );
      expect(
        () => adjustTempo((Uint8List(3200), SpeechTempo.slowSpeech)),
        throwsArgumentError,
      );
      expect(
        () => adjustTempo((Uint8List(4001), SpeechTempo.original)),
        throwsArgumentError,
      );
    },
  );
}
