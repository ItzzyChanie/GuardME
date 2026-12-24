import 'dart:async';
import 'package:latlong2/latlong.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:guardme/features/map_preview.dart';
import 'package:guardme/services/facilities.dart';
import 'package:guardme/services/map_client.dart';
import 'package:guardme/services/safety_location.dart';
import 'part5d_test.dart' show feature, payload, help, service;
import 'package:http/http.dart' as http;
import 'package:guardme/features/nearby.dart';
import 'routing_test.dart' show start;

class _QuietGps extends LocationProvider {
  final events = StreamController<Position>.broadcast();
  @override
  Future<bool> enabled() async => true;
  @override
  Future<LocationPermission> permission() async =>
      LocationPermission.whileInUse;
  @override
  Future<LocationAccuracyStatus> precision() async =>
      LocationAccuracyStatus.precise;
  @override
  Stream<Position> positions() => events.stream;
  @override
  Future<Position?> last() async => position(18);
  Position position(double accuracy) => Position(
    latitude: start.latitude,
    longitude: start.longitude,
    timestamp: DateTime.now(),
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

void main() {
  test(
    'Nearby accepts only recent usable positions within 50 metres',
    () async {
      final p = (await _QuietGps().last())!;
      expect(
        usableForNearby(p, p.timestamp.add(const Duration(seconds: 30))),
        isTrue,
      );
      expect(
        usableForNearby(p, p.timestamp.add(const Duration(seconds: 31))),
        isFalse,
      );
      expect(
        usableForNearby(p, p.timestamp.subtract(const Duration(seconds: 1))),
        isFalse,
      );
      expect(
        usableForNearby(_QuietGps().position(51), DateTime.now()),
        isFalse,
      );
      expect(usableForNearby(_QuietGps().position(50), DateTime.now()), isTrue);
    },
  );
  test(
    'One transient foreground failure retries within rate and credit limits',
    () async {
      final clock = Stopwatch()..start();
      final starts = <int>[];
      final p = service((_) async {
        starts.add(clock.elapsedMilliseconds);
        return starts.length == 1
            ? http.Response('', 503)
            : http.Response(payload([]), 200);
      });
      final page = await p
          .find(start, help, cancel: Completer<void>().future)
          .timeout(const Duration(seconds: 5));
      expect(page.items, isEmpty);
      expect(starts, hasLength(2));
      expect(starts.last - starts.first, greaterThanOrEqualTo(450));
      expect(p.client.budget.credits, 2);
    },
  );
  test('Quota denial is final even for foreground searches', () async {
    var calls = 0;
    final p = service((_) async {
      calls++;
      return http.Response('', 429);
    });
    await expectLater(
      p.find(start, help, cancel: Completer<void>().future),
      throwsA(isA<MapFailure>()),
    );
    expect(calls, 1);
  });
  test(
    'A dismissed nearby sheet does not cancel a shared route lookup',
    () async {
      final response = Completer<http.Response>();
      final p = service((_) => response.future);
      final cancel = Completer<void>();
      final user = p.find(start, help, cancel: cancel.future);
      final route = p.find(start, help);
      cancel.complete();
      response.complete(http.Response(payload([]), 200));
      expect(await route, same(await user));
      expect(p.client.budget.credits, 1);
      expect(p.cache, hasLength(1));
    },
  );
  testWidgets(
    'Cancel while locating keeps the previous list and avoids an obsolete request',
    (tester) async {
      final gps = Completer<LatLng?>();
      final p = service((_) async => throw StateError('unexpected transport'));
      final sample = parsePlaces(
        payload([feature('service.police', name: 'Previous')]).codeUnits,
        start,
        1000,
        help,
        DateTime.now(),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Nearby(
              places: p,
              center: start,
              gps: () => gps.future,
              destination: null,
              sample: sample,
              kind: null,
              publish: (_, _) => fail('obsolete update'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('My GPS'));
      await tester.pump();
      expect(find.text('Previous'), findsOneWidget);
      await tester.tap(find.byTooltip('Cancel search'));
      gps.complete(start);
      await tester.pumpAndSettle();
      expect(find.text('Previous'), findsOneWidget);
      expect(p.client.budget.credits, 0);
    },
  );
  testWidgets('User work goes ahead of queued background samples', (
    tester,
  ) async {
    final b = MapBudget();
    final first = b.reserve(false, () => false);
    await tester.pump();
    await first;
    final starts = <String>[];
    final background = b
        .reserve(false, () => false, background: () => true)
        .then((_) {
          starts.add('background');
        });
    final user = b.reserve(false, () => false).then((_) {
      starts.add('user');
    });
    await tester.pump(const Duration(milliseconds: 500));
    expect(starts, ['user']);
    await tester.pump(const Duration(milliseconds: 500));
    await Future.wait([user, background]);
    expect(starts, ['user', 'background']);
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets(
    'My GPS uses a recent device fix with cached facilities during a silent live stream',
    (tester) async {
      final gps = _QuietGps();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapPreview(client: MapClient(''), provider: gps),
          ),
        ),
      );
      await tester.pump();
      final dynamic state = tester.state(find.byType(MapPreview));
      state.places.cache.add(
        parsePlaces(
          payload([feature('service.police', name: 'Test station')]).codeUnits,
          start,
          1000,
          help,
          DateTime.now(),
        ),
      );
      state.nearby();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('My GPS'));
      var elapsed = 0;
      await tester.pump();
      while (find.text('Test station').evaluate().isEmpty && elapsed < 13000) {
        await tester.pump(const Duration(milliseconds: 100));
        elapsed += 100;
      }
      debugPrint(
        'cache display (simulated ms) $elapsed, edit delay ${suggestionDelay(130).inMilliseconds}',
      );
      expect(find.text('Test station'), findsWidgets);
      expect(elapsed, lessThan(300));
      await tester.pumpWidget(const SizedBox());
      await gps.events.close();
    },
  );
}
