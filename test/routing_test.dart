import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:guardme/features/navigation_marker.dart';
import 'package:guardme/features/map_preview.dart';
import 'package:guardme/services/facilities.dart';
import 'package:guardme/services/safety_location.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:guardme/services/navigation.dart';
import 'package:guardme/services/map_client.dart';
import 'package:guardme/services/routing.dart';
import 'package:guardme/services/route_model.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

const start = LatLng(14, 121), finish = LatLng(14.001, 121);
Trip trip([TravelMode mode = TravelMode.walking]) =>
    (from: start, to: finish, mode: mode);
final epoch = DateTime.utc(2026);
Position sample(
  int sec,
  double north, {
  double east = 0,
  double speed = 0,
  double heading = 0,
  double uncertainty = 0,
  bool live = false,
  double accuracy = 5,
}) => Position(
  latitude: 14 + north / 111195,
  longitude: 121 + east / 108000,
  timestamp: live ? DateTime.now() : epoch.add(Duration(seconds: sec)),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: heading,
  headingAccuracy: uncertainty,
  speed: speed,
  speedAccuracy: 0,
);
bool observe(Navigation n, Position p) => n.observe(p, p.timestamp);

Map<String, dynamic> result({
  bool bike = false,
  String street = 'Main',
  int count = 1,
}) {
  final points = [
    [121, 14],
    [121, 14.0005],
    [121, 14.001],
  ];
  return {
    'features': [
      for (int i = 0; i < count; i++)
        {
          'geometry': {
            'type': bike ? 'MultiLineString' : 'LineString',
            'coordinates': bike ? [points] : points,
          },
          'properties': bike
              ? {
                  'mode': 'motorcycle',
                  'distance': 112,
                  'time': 40,
                  'legs': [
                    {
                      'steps': [
                        {
                          'road_class': 'residential',
                          'name': street,
                          'from_index': 1,
                          'instruction': {'text': 'Turn left'},
                        },
                      ],
                    },
                  ],
                }
              : {
                  'summary': {'distance': 112, 'duration': 100 - i},
                  'segments': [
                    {
                      'steps': [
                        {
                          'instruction': 'Turn right',
                          'way_points': [1, 2],
                        },
                      ],
                    },
                  ],
                },
        },
    ],
  };
}

RoadRoute road() => parseRoutes(result(), trip()).current;
Directions source(MockClient handler, {DirectionsBudget? budget}) {
  final maps = MapClient('test', budget: MapBudget());
  final directions = Directions(
    maps,
    ors: 'test',
    client: handler,
    budget: budget ?? DirectionsBudget(),
  );
  addTearDown(() {
    directions.close();
    maps.close();
  });
  return directions;
}

class _Tracking extends LocationProvider {
  final stream = StreamController<Position>.broadcast();
  @override
  Future<bool> enabled() async => true;
  @override
  Future<LocationPermission> permission() async =>
      LocationPermission.whileInUse;
  @override
  Future<LocationAccuracyStatus> precision() async =>
      LocationAccuracyStatus.precise;
  @override
  Future<Position?> last() async => null;
  @override
  Stream<Position> positions() => stream.stream;
}

class _Routes implements RoutingProvider {
  final calls = <TravelMode>[];
  bool unavailable = false;
  @override
  Future<RouteChoices> routes(Trip trip, Future<void> abort) async {
    calls.add(trip.mode);
    if (unavailable) throw const RouteFailure('Directions timed out.');
    return parseRoutes(result(bike: trip.mode == TravelMode.motorcycle), trip);
  }
}

void main() {
  testWidgets(
    'offline preview survives tab change, supports GPS and compass, and reconnects',
    (tester) async {
      var online = true;
      final messenger = tester.binding.defaultBinaryMessenger;
      addTearDown(() {
        messenger.setMockMethodCallHandler(
          const MethodChannel('guardme/navigation'),
          null,
        );
      });
      const compass = MethodChannel('guardme/navigation_compass');
      messenger.setMockMethodCallHandler(compass, (_) async => null);
      messenger.setMockMethodCallHandler(
        const MethodChannel('guardme/navigation'),
        (call) async => call.method == 'online' ? online : null,
      );
      final gps = _Tracking();
      final api = _Routes();
      final session = MapSession();
      Future<void> openMap() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MapPreview(
                session: session,
                client: MapClient(''),
                routing: api,
                provider: gps,
              ),
            ),
          ),
        );
        await tester.pump();
        gps.stream.add(sample(0, 0, live: true));
        await tester.pumpAndSettle();
      }

      await openMap();
      final dynamic state = tester.state(find.byType(MapPreview));
      state.select((label: 'Test destination', point: finish));
      await tester.pumpAndSettle();
      final original = state.choices;
      expect(original, isNotNull);
      final page = PlaceSample(
        start,
        1000,
        PlaceGroup.assistance,
        DateTime.now(),
        const [],
        0,
        false,
      );
      state.places.cache.add(page);
      state.pins = page;
      // Interrupt a mode switch during its debounce, before directions load.
      await tester.tap(find.text('Driving'));
      await tester.pump(const Duration(milliseconds: 30));
      expect(state.loading, isTrue);
      online = false;
      await state.checkNetwork();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(state.offline, isTrue);
      await tester.tap(find.text('Driving'));
      await tester.pumpAndSettle();
      expect(state.choices, same(original));
      await tester.pumpWidget(const SizedBox());
      await openMap();
      await tester.tap(find.text('Show last route'));
      await tester.pumpAndSettle();
      final dynamic restored = tester.state(find.byType(MapPreview));
      expect(restored.pins, same(page));
      expect(
        await restored.places.find(start, PlaceGroup.assistance),
        same(page),
      );
      expect(restored.choices, same(original));
      expect(restored.nav, isNull);
      await tester.ensureVisible(find.text('Start navigation'));
      await tester.tap(find.text('Start navigation'));
      await tester.pumpAndSettle();
      expect(gps.stream.hasListener, isTrue);
      gps.stream.add(sample(1, 2, live: true));
      await tester.pumpAndSettle();
      await messenger.handlePlatformMessage(
        compass.name,
        const StandardMethodCodec().encodeSuccessEnvelope(90.0),
        null,
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('phone-heading-arrow')), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.alt_route),
            )
            .onPressed,
        isNull,
      );
      expect(api.calls, [TravelMode.walking]);
      online = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(restored.offline, isFalse);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.alt_route),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.text('End Navigation'));
      await tester.pump();
      expect(session.preview, isNull);
      await tester.pumpWidget(const SizedBox());
      await gps.stream.close();
    },
  );

  testWidgets('facility preview reuses routing and waits for Start', (
    tester,
  ) async {
    final gps = _Tracking();
    final api = _Routes();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapPreview(client: MapClient(''), routing: api, provider: gps),
        ),
      ),
    );
    await tester.pump();
    gps.stream.add(sample(0, 0, live: true));
    await tester.pumpAndSettle();
    final dynamic state = tester.state(find.byType(MapPreview));
    state.previewFacility(
      const Facility(
        'id',
        finish,
        Kind.hospital,
        'Test Hospital',
        null,
        null,
        null,
      ),
    );
    await tester.pumpAndSettle();
    expect(api.calls, [TravelMode.walking]);
    expect(state.selected.point, finish);
    expect(state.nav, isNull);
    expect(find.text('Start navigation'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(state.environment.value.route.trip.to, finish);
    final sheet = find.byKey(const ValueKey('environment-panel'));
    final initial = tester.getSize(sheet).height;
    await tester.tap(find.byKey(const ValueKey('environment-handle')));
    await tester.pumpAndSettle();
    expect(tester.getSize(sheet).height, greaterThan(initial));
    await tester.ensureVisible(find.text('Road data coverage'));
    await tester.tap(find.text('Road data coverage'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Surface ·'), findsOneWidget);
    expect(state.nav, isNull);
    expect(api.calls, [TravelMode.walking]);
    await tester.pumpWidget(const SizedBox());
    await gps.stream.close();
  });

  testWidgets('mode switch, foreground session and end release GPS', (
    tester,
  ) async {
    const channel = MethodChannel('guardme/navigation_compass');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => null,
    );
    final gps = _Tracking();
    final api = _Routes();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapPreview(client: MapClient(''), routing: api, provider: gps),
        ),
      ),
    );
    await tester.pump();
    gps.stream.add(sample(0, 0, live: true));
    await tester.pumpAndSettle();
    final dynamic state = tester.state(find.byType(MapPreview));
    state.select((label: 'Test destination', point: finish));
    await tester.pumpAndSettle();
    final modes = [
      for (final mode in TravelMode.values)
        tester.getRect(
          find
              .ancestor(
                of: find.text(mode.label),
                matching: find.byType(InkWell),
              )
              .first,
        ),
    ];
    for (var i = 1; i < modes.length; i++) {
      expect(modes[i].left - modes[i - 1].right, greaterThanOrEqualTo(8));
    }
    await tester.tap(find.text('Motorcycle'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Start navigation'), findsNothing);
    for (final name in ['Driving', 'Motorcycle', 'Walking']) {
      await tester.tap(find.text(name));
      await tester.pump(const Duration(milliseconds: 230));
      await tester.pumpAndSettle();
    }
    expect(api.calls, TravelMode.values);
    await tester.tap(find.text('Start navigation'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('environment-panel')), findsNothing);
    expect(gps.stream.hasListener, isTrue);
    final arrow = find.byKey(const ValueKey('phone-heading-arrow'));
    expect(arrow, findsNothing);
    // Simulate platform compass events while the road goes north.
    Future<void> compass(double? angle) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeSuccessEnvelope(angle),
        null,
      );
      await tester.pump();
    }

    await compass(180);
    expect(arrow, findsOneWidget);
    expect(
      tester.widget<Transform>(arrow).transform.entry(1, 1),
      closeTo(-1, 1e-6),
    );
    expect(find.text('Route ahead'), findsNothing);
    expect(find.text('Your heading'), findsNothing);
    gps.stream.add(
      sample(1, 2, live: true, speed: 5, heading: 90, uncertainty: 4),
    );
    await tester.pumpAndSettle();
    await compass(180);
    expect(
      tester.widget<Transform>(arrow).transform.entry(1, 1),
      closeTo(-1, 1e-6),
    );
    await tester.tap(find.byTooltip('Use heading up'));
    await tester.pump();
    await compass(270);
    expect(tester.widget<Transform>(arrow).transform.entry(1, 0), lessThan(0));
    await tester.pump(const Duration(milliseconds: 260));
    expect(state.north.value, closeTo(-state.bearing.value, .01));
    await tester.tap(find.byTooltip('Use north up'));
    await tester.pump();
    expect(state.north.value, 0);
    // The two-metre GPS update advanced progress independently of heading.
    expect(find.textContaining('110 m'), findsOneWidget);
    api.unavailable = true;
    await tester.tap(find.byTooltip('Recalculate'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Update failed'), findsOneWidget);
    expect(arrow, findsOneWidget);
    await compass(null);
    expect(arrow, findsNothing);
    expect(find.textContaining('Off route'), findsNothing);
    expect(find.textContaining('110 m'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(gps.stream.hasListener, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(gps.stream.hasListener, isTrue);
    await tester.tap(find.text('End Navigation'));
    await tester.pump();
    gps.stream.add(sample(0, 0, live: true));
    await tester.pumpAndSettle();
    expect(gps.stream.hasListener, isFalse);
    expect(find.text('End Navigation'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await gps.stream.close();
  });
  for (final mode in TravelMode.values) {
    test('provider generates and parses ${mode.name}', () async {
      final bike = mode == TravelMode.motorcycle;
      final api = source(
        MockClient((request) async {
          expect(request.followRedirects, isFalse);
          if (bike) {
            expect(request.url.queryParameters['mode'], 'motorcycle');
            expect(request.url.queryParameters['avoid'], 'highways|tolls');
            expect(
              request.url.queryParameters['details'],
              contains('route_details'),
            );
          } else {
            expect(request.url.host, 'api.heigit.org');
            expect(request.url.path, endsWith('/${mode.profile}/geojson'));
            expect(
              jsonDecode(request.body)['alternative_routes']['target_count'],
              3,
            );
            expect(request.url.query, isEmpty);
          }
          return http.Response(jsonEncode(result(bike: bike)), 200);
        }),
      );
      final route = (await RouteRequests(api).load(trip(mode))).current;
      expect(route.trip.mode, mode);
      expect(route.points.last, finish);
      expect(route.distance, 112);
      expect(route.seconds, bike ? 40 : 100);
      expect(route.steps.single.text, bike ? 'Turn left' : 'Turn right');
      expect(api.maps.budget.credits, bike ? 4 : 0);
    });
  }
  test('a GPS course alone cannot supply the device heading', () {
    final sensor = BearingController();
    sensor.accept(sample(1, 0, speed: 10, heading: 90, uncertainty: 5));
    expect(sensor.value, isNull);
    sensor.dispose();
  });
  test('compass smoothing takes the short turn through north in reverse', () {
    final filter = HeadingFilter();
    filter.update(1);
    expect(filter.update(359), inExclusiveRange(0, 1));
  });
  test('unreliable compass clears rotation before reacquisition', () {
    final filter = HeadingFilter();
    expect(filter.update(180), 180);
    for (final invalid in [null, -1.0, 360.0, double.infinity, double.nan]) {
      expect(filter.update(invalid), isNull);
      expect(filter.update(45), 45);
    }
  });
  test('fastest by duration with selectable alternatives', () {
    final c = parseRoutes(result(count: 3), trip());
    expect(c.fastest, 2);
    c.selected = 0;
    expect(c.current.seconds, 100);
  });
  test('reject expressway even when marked untolled', () {
    expect(
      () => parseRoutes(
        result(bike: true, street: 'South Luzon Expressway'),
        trip(TravelMode.motorcycle),
      ),
      throwsA(isA<RouteFailure>()),
    );
  });
  test('reject missing geometry, wrong mode and empty result', () {
    final r = result(bike: true);
    r['features'][0]['geometry']['coordinates'] = [];
    expect(
      () => parseRoutes(r, trip(TravelMode.motorcycle)),
      throwsA(isA<RouteFailure>()),
    );
    expect(
      () => parseRoutes(result(), trip(TravelMode.motorcycle)),
      throwsA(isA<RouteFailure>()),
    );
    expect(
      () => parseRoutes(result(count: 0), trip()),
      throwsA(isA<RouteFailure>()),
    );
  });
  test('progress, next maneuver, accuracy, stale observations and arrival', () {
    final n = Navigation(road());
    observe(n, sample(0, 0));
    observe(n, sample(10, 30));
    expect(n.next!.distance, closeTo(25, 2));
    expect(n.eta, lessThan(80));
    observe(n, sample(12, 90, accuracy: 55));
    n.observe(sample(13, 70), epoch.add(const Duration(seconds: 60)));
    expect(n.along, closeTo(30, 1));
    observe(n, sample(25, 70));
    observe(n, sample(35, 105));
    expect(n.arrived, isFalse);
    observe(n, sample(38, 110));
    expect(n.arrived, isTrue);
  });
  test('movement, repeated fixes, cooldown and failed auto retry guard', () {
    final n = Navigation(road());
    observe(n, sample(0, 0));
    expect(observe(n, sample(1, 0, east: 45)), isFalse);
    expect(observe(n, sample(4, 0, east: 48)), isFalse);
    expect(observe(n, sample(7, 0, east: 49)), isFalse);
    expect(observe(n, sample(10, 0, east: 62)), isTrue);
    expect(n.reserve(epoch), isTrue);
    expect(n.reserve(epoch.add(const Duration(minutes: 2))), isFalse);
    n.pending = false;
    expect(n.reserve(epoch.add(const Duration(seconds: 59))), isFalse);
    n.failed = true;
    final later = epoch.add(const Duration(minutes: 2));
    expect(n.reserve(later), isFalse);
    expect(n.reserve(later, manual: true), isTrue);
  });
  test('overlapping return leg cannot advance to the end', () {
    final n = Navigation(
      RoadRoute(
        'loop',
        'test',
        (from: start, to: start, mode: TravelMode.walking),
        [start, finish, start],
        222,
        190,
        [],
      ),
    );
    observe(n, sample(0, 0));
    observe(n, sample(4, 5));
    expect(n.along, lessThan(10));
    expect(n.arrived, isFalse);
  });
  test('deduplicates and cancels on mode switch and end', () async {
    final fake = _Delayed();
    final requests = RouteRequests(fake);
    final a = requests.load(trip());
    expect(requests.load(trip()), same(a));
    final b = requests.load(trip(TravelMode.driving));
    requests.cancel();
    await Future.wait([a, b]);
    expect(fake.stopped, [TravelMode.walking, TravelMode.driving]);
  });
  for (final entry in {
    401: 'key',
    403: 'quota',
    429: 'rate limit',
    503: 'unavailable',
    408: 'timed out',
    404: 'No route',
    0: 'connection',
  }.entries) {
    test('sanitized error ${entry.key}', () async {
      final api = source(
        MockClient((_) async {
          if (entry.key == 0) throw const SocketException('private');
          return http.Response(
            entry.key == 403 ? 'quota exceeded' : 'private',
            entry.key,
          );
        }),
      );
      await expectLater(
        RouteRequests(api).load(trip()),
        throwsA(
          isA<RouteFailure>().having(
            (e) => e.message,
            'message',
            allOf(contains(entry.value), isNot(contains('private'))),
          ),
        ),
      );
    });
  }
  test(
    'recent mode reuse is bounded by age, pin, mode and GPS displacement',
    () async {
      var now = epoch;
      final provider = _Routes();
      final queue = RouteRequests(provider, now: () => now);
      final first = await queue.load(trip());
      await queue.load(trip(TravelMode.driving));
      expect(await queue.load(trip()), same(first));
      expect(provider.calls.length, 2);
      expect(queue.recent(trip(), pinned: true), isNull);
      expect(
        queue.recent((
          from: const LatLng(14.00015, 121),
          to: finish,
          mode: TravelMode.walking,
        )),
        isNull,
      );
      expect(
        queue.recent((
          from: start,
          to: const LatLng(14.002, 121),
          mode: TravelMode.walking,
        )),
        isNull,
      );
      now = epoch.add(const Duration(minutes: 2));
      expect(queue.recent(trip()), isNull);
      await queue.load(trip());
      await queue.load(trip(), refresh: true);
      expect(provider.calls.length, 4);
      queue.clear();
      expect(queue.recent(trip()), isNull);
    },
  );
  test('obsolete completion cannot seed the active cache', () async {
    final queue = RouteRequests(_Delayed());
    final first = queue.load(trip());
    final second = queue.load(trip(TravelMode.driving));
    await first;
    expect(queue.recent(trip()), isNull);
    queue.cancel();
    await second;
  });
  test(
    'one timed out request retries with primary only, budgeted twice',
    () async {
      final count = DirectionsBudget();
      var calls = 0;
      final maps = MapClient('test');
      final api = Directions(
        maps,
        ors: 'test',
        budget: count,
        deadline: const Duration(milliseconds: 25),
        backoff: Duration.zero,
        client: MockClient((req) async {
          if (++calls == 1) return Completer<http.Response>().future;
          expect(jsonDecode(req.body), isNot(contains('alternative_routes')));
          return http.Response(jsonEncode(result()), 200);
        }),
      );
      addTearDown(() {
        api.close();
        maps.close();
      });
      final response = await RouteRequests(api).load(trip());
      expect(response.routes.length, 1);
      expect(count.starts.length, 2);
    },
  );
  test('quota response never triggers automatic retry', () async {
    var calls = 0;
    final api = source(
      MockClient((req) async {
        calls++;
        return http.Response('daily limit', 429);
      }),
    );
    for (var i = 0; i < 2; i++) {
      await expectLater(
        RouteRequests(api).load(trip()),
        throwsA(isA<RouteFailure>()),
      );
    }
    expect(calls, 1);
  });
  test('eight compass directions, wrap and map orientation', () {
    for (var i = 0; i < 360; i += 45) {
      final h = HeadingFilter().update(i.toDouble());
      expect(screenBearing(h!, 0), i);
      expect(screenBearing(h, -h), 0);
    }
    final filter = HeadingFilter();
    filter.update(359);
    expect(turnDelta(359, 1), 2);
    expect(turnDelta(1, 359), -2);
    expect(filter.update(1), greaterThan(359));
    expect(screenBearing(45, 90), 135);
  });
  test(
    'GPS course still informs route matching while the compass turns independently',
    () {
      final p = sample(3, 0, speed: 6, heading: 90, uncertainty: 6);
      expect(travelCourse(p), 90);
      final f = HeadingFilter();
      expect(f.update(210), 210);
      expect(f.update(210.5), 210);
      expect(f.update(240), inExclusiveRange(210, 240));
      expect(travelCourse(sample(4, 0, heading: 80, uncertainty: 4)), isNull);
    },
  );
  test('only interpolate short observed moving fixes', () {
    final prev = sample(0, 0);
    expect(
      interpolateFix(prev, sample(1, 3, speed: 2), TravelMode.walking),
      isTrue,
    );
    expect(interpolateFix(prev, sample(1, 3), TravelMode.walking), isFalse);
    expect(
      interpolateFix(prev, sample(6, 40, speed: 8), TravelMode.driving),
      isFalse,
    );
    expect(
      interpolateFix(prev, sample(1, 150, speed: 8), TravelMode.driving),
      isFalse,
    );
  });
  test(
    'loss holds progress and resets arrival evidence until two new fixes',
    () {
      final n = Navigation(road());
      observe(n, sample(0, 0));
      observe(n, sample(12, 55));
      observe(n, sample(24, 105));
      final hold = n.remaining;
      n.signalLost();
      observe(n, sample(25, 110, accuracy: 90));
      expect(n.remaining, hold);
      observe(n, sample(55, 108));
      expect(n.arrived, isFalse);
      observe(n, sample(57, 110));
      expect(n.arrived, isTrue);
    },
  );
  test('opposite parallel return road cannot steal forward progress', () {
    const end = LatLng(14, 121.00005);
    final r = RoadRoute(
      'parallel',
      'test',
      (from: start, to: end, mode: TravelMode.driving),
      [
        start,
        const LatLng(14.0004, 121),
        const LatLng(14.0004, 121.00005),
        end,
      ],
      94,
      30,
      [],
    );
    final n = Navigation(r);
    observe(n, sample(0, 15, east: 5, speed: 5, heading: 0, uncertainty: 6));
    expect(n.along, closeTo(15, 1));
    expect(n.arrived, isFalse);
  });
  test('known structure change is held with uncertain GPS', () {
    final route = RoadRoute(
      'bridge',
      'test',
      trip(TravelMode.motorcycle),
      [start, const LatLng(14.0002, 121), finish],
      111,
      40,
      [],
      roads: [
        {'from_index': 1, 'to_index': 2, 'bridge': true},
      ],
    );
    final n = Navigation(route);
    observe(n, sample(0, 0));
    observe(n, sample(3, 65, accuracy: 29));
    expect(n.along, lessThan(30));
    observe(n, sample(6, 70, accuracy: 5, speed: 20, uncertainty: 6));
    expect(n.along, greaterThan(60));
  });
  test('rolling daily and minute caps', () {
    final b = DirectionsBudget(daily: 1)..reserve(epoch);
    expect(() => b.reserve(epoch), throwsA(isA<RouteFailure>()));
    b.reserve(epoch.add(const Duration(days: 1)));
    final m = DirectionsBudget();
    for (int i = 0; i < 35; i++) {
      m.reserve(epoch);
    }
    expect(() => m.reserve(epoch), throwsA(isA<RouteFailure>()));
  });
}

class _Delayed implements RoutingProvider {
  final stopped = <TravelMode>[];
  @override
  Future<RouteChoices> routes(Trip trip, Future<void> abort) async {
    await abort;
    stopped.add(trip.mode);
    return RouteChoices([road()]);
  }
}
