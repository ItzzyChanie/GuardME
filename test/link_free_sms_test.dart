import 'package:guardme/services/safety_services.dart';
import 'package:guardme/services/link_free_sms.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

void main() {
  final activation = DateTime(2026, 12, 18, 12, 30);
  Position fix([double lat = 14.0, double lon = 120.0, double accuracy = 20]) =>
      Position(
        latitude: lat,
        longitude: lon,
        timestamp: activation,
        accuracy: accuracy,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      );
  const opening = 'GUARDME SOS! I need help. Call me now.';
  test('GSM extensions use two units and Unicode cannot pass as GSM', () {
    expect(smsSeptets(r'^{}\[~]|€'), 18);
    expect(smsSeptets('🙂'), isNull);
    expect(smsSeptets('A' * 153 + '^'), 155);
    expect(smsSeptets('A' * 154 + '^'), 156);
  });
  test('complete timestamp and maximum fix survive production limit', () {
    for (final p in [null, fix(-90, -180, 5000), fix(90, 180, 0.1)]) {
      for (final age in [null, const Duration(seconds: 300)]) {
        final body = emergencyMessage(
          activation,
          p,
          cachedAge: age,
          approximate: true,
        );
        expect(smsSeptets(body)!, lessThanOrEqualTo(155));
        expect(body, endsWith(smsTimestamp(activation)));
        if (p != null) {
          expect(body, contains(coordinates(p)));
          expect(body, contains('${p.accuracy.ceil()}m'));
        }
      }
    }
  });
  test('four release activations share the complete link-free body', () {
    for (final trigger in [
      SosTrigger.manual,
      SosTrigger.shake,
      SosTrigger.quickSettings,
      SosTrigger.homeScreenWidget,
    ]) {
      final p = fix();
      expect(
        emergencyMessage(activation, p, trigger: trigger),
        '$opening\n${coordinates(p)}\nFresh fix: 20m accuracy.\n${smsTimestamp(activation)}',
      );
    }
  });
  test(
    'production default preserves opening and useful unavailable fallback',
    () {
      expect(
        emergencyMessage(activation, null),
        '$opening\nGPS: Location unavailable.\n${smsTimestamp(activation)}',
      );
    },
  );
  test(
    'B2 message explicitly identifies the test, GPS, accuracy and activation time',
    () {
      final body = linkFreeMessage(activation, fix(), test: true);
      expect(
        body,
        'GUARDME TEST - NO EMERGENCY.\nGPS: Latitude: 14.000000, Longitude: 120.000000\nFresh fix: 20m accuracy.\n${smsTimestamp(activation)}',
      );
      expect(smsTimestamp(activation), startsWith('18 Dec 12:30 '));
      if (activation.timeZoneOffset == const Duration(hours: 8)) {
        expect(body, endsWith('PHT.'));
      }
    },
  );
  test('negative signs and boundary ranges', () {
    expect(
      coordinates(fix(-90, -180)),
      'GPS: Latitude: -90.000000, Longitude: -180.000000',
    );
    for (final p in [
      fix(90.1),
      fix(0, -180.01),
      fix(double.nan),
      fix(0, double.infinity),
    ]) {
      expect(() => coordinates(p), throwsFormatException);
    }
  });
  test(
    'production compaction retains labels, cached age and approximate uncertainty',
    () {
      final p = fix(-89.999999, -179.999999, 5000);
      final body = linkFreeMessage(
        activation,
        p,
        test: false,
        cachedAge: const Duration(seconds: 300),
      );
      expect(body, startsWith(opening));
      expect(body, contains(coordinates(p)));
      expect(body, contains('Last known'));
      expect(body, contains('300s ago'));
      expect(body, contains('Approx.'));
      expect(body, contains('5000m'));
      expect(body, contains('12:30'));
      expect(body.length, lessThanOrEqualTo(155));
    },
  );
  test('all templates use basic GSM characters and contain no links', () {
    for (final test in [true, false]) {
      for (final p in [null, fix(), fix(-14, -120, 501)]) {
        for (final age in [null, const Duration(seconds: 120)]) {
          final body = linkFreeMessage(
            activation,
            p,
            test: test,
            cachedAge: age,
          );
          expect(body, matches(RegExp(r'^[A-Za-z0-9 !.,:+\n-]+$')));
          expect(
            body,
            isNot(
              matches(
                RegExp(
                  r'https?://|www\.|[a-z]+\.[a-z]+|@',
                  caseSensitive: false,
                ),
              ),
            ),
          );
          if (p != null && p.accuracy >= 100) {
            expect(body, contains('Approx.'));
          }
          if (p != null && age != null) {
            expect(body, contains('Last known'));
          }
        }
      }
    }
  });
  test(
    'fresh production message stays compact and never removes the requested opening',
    () {
      final body = emergencyMessage(activation, fix());
      expect(body, startsWith(opening));
      expect(body, contains('Fresh'));
      expect(body, contains('20m'));
      expect(body.length, lessThanOrEqualTo(155));
    },
  );

  test(
    'default emergency builder always uses the exact link-free production template',
    () {
      for (final p in [null, fix(), fix(-14, -120, 501)]) {
        for (final age in [null, const Duration(seconds: 120)]) {
          final body = emergencyMessage(activation, p, cachedAge: age);
          expect(
            body,
            linkFreeMessage(activation, p, test: false, cachedAge: age),
          );
          expect(body.split('\n').first, opening);
          expect(body, isNot(contains(testHeader)));
          expect(body, isNot(contains('/')));
          if (p != null) {
            expect(body, contains(coordinates(p)));
          }
        }
      }
    },
  );
}
