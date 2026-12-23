import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/nearby.dart';
import 'package:guardme/services/environment.dart';
import 'package:guardme/services/facilities.dart';
import 'package:guardme/services/map_client.dart';
import 'package:guardme/services/road_evidence.dart';
import 'package:guardme/services/route_model.dart';
import 'package:guardme/services/routing.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'routing_test.dart' show start, finish, trip, result, road, epoch;

const help = PlaceGroup.assistance;
Map feature(String key, {String? name, double lat = 14.001}) => {
  'properties': {
    'categories': [key],
    'name': name,
  },
  'geometry': {
    'coordinates': [121, lat],
  },
};
String payload(List rows) => jsonEncode({'features': rows});
PlaceSample parsed(List rows, [PlaceGroup group = help]) =>
    parsePlaces(utf8.encode(payload(rows)), start, 1000, group, epoch);

Places service(
  Future<http.Response> Function(http.Request) send, {
  DateTime Function()? clock,
  int limit = 16,
}) {
  final client = MapClient(
    'fake',
    budget: MapBudget(),
    transport: MockClient(send),
  );
  final places = Places(client, clock: clock, limit: limit);
  addTearDown(() {
    places.close();
    client.close();
  });
  return places;
}

Map way(int id, {double shift = 0, Map<String, String> tags = const {}}) => {
  'type': 'way',
  'id': id,
  'tags': {'highway': 'residential', 'lit': 'no', ...tags},
  'geometry': [
    for (final p in [start, finish])
      {'lat': p.latitude, 'lon': p.longitude + shift},
  ],
};

void main() {
  test('offline places and tile misses never reach the transport', () async {
    var calls = 0;
    var time = epoch;
    final places = service((_) async {
      calls++;
      return http.Response(payload([feature('healthcare.hospital')]), 200);
    }, clock: () => time);
    final hit = await places.find(start, help);
    places.client.offline.value = true;
    expect(await places.find(start, help, refresh: true), same(hit));
    final unavailable = throwsA(isA<MapFailure>());
    await expectLater(places.find(start, help, radius: 3000), unavailable);
    await expectLater(
      places.client.get(Uri.https('maps.geoapify.com', '/tile')),
      unavailable,
    );
    time = time.add(const Duration(minutes: 15));
    await expectLater(places.find(start, help), unavailable);
    expect(calls, 1);
    places.client.offline.value = false;
    await places.find(start, help);
    expect(calls, 2);
  });

  testWidgets(
    'public area starts while assistance is slow and shares one lookup',
    (tester) async {
      final helpResponse = Completer<http.Response>();
      var calls = 0;
      final p = service((request) async {
        calls++;
        if (request.url.queryParameters['categories'] == help.categories) {
          return helpResponse.future;
        }
        return http.Response(payload([feature('healthcare.pharmacy')]), 200);
      });
      final r = road();
      final data = analyzeRoute(r, p, () => false);
      await tester.pump();
      expect(calls, 1);
      await tester.pump(const Duration(milliseconds: 500));
      expect(calls, 2);
      final center = corridor(r).single;
      final page = await p.find(center, PlaceGroup.public);
      expect(page.items.single.kind, Kind.pharmacy);
      expect(helpResponse.isCompleted, false);
      helpResponse.complete(http.Response(payload([]), 200));
      await tester.pump(const Duration(milliseconds: 500));
      expect((await data)!.samples, contains(page));
      expect(calls, 2);
    },
  );
  testWidgets(
    'switching categories immediately reuses the same area during a refresh',
    (tester) async {
      var at = epoch;
      final response = Completer<http.Response>();
      final p = service((_) => response.future, clock: () => at);
      final assistance = parsed([feature('service.police', name: 'Station')]);
      final shops = parsed([
        feature('commercial.convenience', name: 'Corner store'),
      ], PlaceGroup.public);
      p.cache.addAll([assistance, shops]);
      at = epoch.add(const Duration(minutes: 1));
      PlaceSample? shown;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Nearby(
              places: p,
              center: start,
              gps: () async => start,
              destination: null,
              sample: assistance,
              kind: null,
              publish: (s, _) => shown = s,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Refresh'));
      await tester.pump();
      expect(find.text('Station'), findsOneWidget);
      await tester.tap(find.text('Public places'));
      await tester.pump();
      expect(shown, shops);
      expect(find.text('Corner store'), findsOneWidget);
      response.complete(http.Response(payload([]), 200));
      await tester.pump(const Duration(seconds: 1));
      expect(shown, shops);
      expect(p.client.budget.credits, 1);
    },
  );
  testWidgets('daily Places cap preserves ordinary map headroom', (
    tester,
  ) async {
    final budget = MapBudget();
    for (var i = 0; i < 80; i++) {
      final pending = budget.reserve(false, () => false, place: true);
      await tester.pump();
      await pending;
      await tester.pump(const Duration(milliseconds: 501));
    }
    await expectLater(
      budget.reserve(false, () => false, place: true),
      throwsA(isA<MapFailure>()),
    );
    expect(budget.credits, 80);
    budget.charge(false, DateTime.now().toUtc());
  });
  test('distinguish services, public places and unverified offices', () {
    final s = parsed([
      feature('office.government', name: 'Tax Office'),
      feature('office.government', name: 'Barangay Uno Hall'),
      feature('service.police'),
      feature('service.fire_station'),
      feature('healthcare.hospital'),
      feature('healthcare.clinic_or_praxis.general'),
      feature('emergency.ambulance_station'),
      feature('education.school'),
    ]);
    expect(
      s.items.map((e) => e.kind),
      unorderedEquals([
        Kind.hall,
        Kind.police,
        Kind.fire,
        Kind.hospital,
        Kind.clinic,
        Kind.rescue,
      ]),
    );
    expect(filtered(s, Kind.fire).single.phone, isNull);
    expect(
      parsed([
        feature('healthcare.pharmacy'),
        feature('education.school'),
        feature('commercial.shopping_mall'),
      ], PlaceGroup.public).items.length,
      3,
    );
  });
  test('skip malformed, out-of-radius and duplicate providers', () {
    final row = feature('service.police');
    final s = parsed([{}, row, row, feature('service.fire_station', lat: 15)]);
    expect(s.items.single.name, isNull);
    expect(s.incomplete, isTrue);
    expect(parsed([]).incomplete, isFalse);
    expect(
      () => parsePlaces([1], start, 1000, help, epoch),
      throwsFormatException,
    );
  });
  test('marker placement, cap and selection', () {
    final s = parsed([
      for (int i = 0; i < 12; i++)
        feature('service.police', name: 'Station $i', lat: 14 + i * .0006),
    ]);
    Facility? selected;
    final layer = placeMarkers(s, null, (f) => selected = f) as MarkerLayer;
    expect(layer.markers.length, 8);
    expect(layer.markers.first.point, start);
    ((layer.markers.first.child as Material).child as IconButton).onPressed!();
    expect(selected, s.items.first);
  });
  testWidgets(
    'facility selection shows unknown hours and returns preview only',
    (tester) async {
      final s = parsed([feature('service.police', name: 'Station A')]);
      Facility? chosen;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  chosen = await placeInfo(context, s, s.items.first);
                },
                child: const Text('Select'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      expect(find.text('Station A'), findsOneWidget);
      expect(find.text('Hours unavailable'), findsOneWidget);
      expect(chosen, isNull);
      await tester.tap(find.text('Preview directions'));
      await tester.pumpAndSettle();
      expect(chosen!.point, finish);
    },
  );
  test('overlap, radius expansion, expiry and eviction', () async {
    var now = epoch;
    final radii = <String>[];
    final p = service(
      (r) async {
        radii.add(r.url.queryParameters['filter']!.split(',').last);
        expect(r.url.queryParameters['limit'], '20');
        return http.Response(payload([]), 200);
      },
      clock: () => now,
      limit: 1,
    );
    await Future.wait([
      p.find(start, help),
      p.find(const LatLng(14.0001, 121), help),
    ]);
    await p.find(start, help, refresh: true);
    expect(radii, ['1000']);
    now = now.add(const Duration(minutes: 16));
    await p.find(start, help);
    await p.find(start, help, radius: 3000);
    expect(p.cache.length, 1);
    expect(radii, ['1000', '1000', '3000']);
    await expectLater(
      p.find(start, help, radius: 9000),
      throwsA(isA<MapFailure>()),
    );
  });
  test(
    'rate limits block repeated places without blocking route budget',
    () async {
      var sent = 0;
      final p = service((_) async {
        sent++;
        return http.Response('Daily limit', 429);
      });
      final r = road();
      final env = await analyzeRoute(r, p, () => false);
      expect(env!.failures.length, 2);
      expect(sent, 1);
      expect(env.proximity(0, help, epoch).state, Evidence.failed);
      expect(env.route, r);
      p.client.budget.charge(false, DateTime.now().toUtc());
    },
  );
  test('invalid transport payload does not populate cache', () async {
    final p = service((_) async => http.Response('x' * 262145, 200));
    await expectLater(p.find(start, help), throwsA(isA<MapFailure>()));
    expect(p.cache, isEmpty);
  });
  test('network failure remains local and has no retry', () async {
    var n = 0;
    final p = service((_) async {
      n++;
      throw TimeoutException('timeout');
    });
    await expectLater(p.find(start, help), throwsA(isA<MapFailure>()));
    expect(n, 1);
  });
  test('ignore obsolete mode response', () async {
    var obsolete = false;
    final p = service((_) async {
      obsolete = true;
      return http.Response(payload([]), 200);
    });
    expect(await analyzeRoute(road(), p, () => obsolete), isNull);
  });
  test('provider ranges, unknown codes and weighted coverage', () async {
    final d = result();
    d['features'][0]['properties']['extras'] = {
      'surface': {
        'values': [
          [0, 1, 3],
          [1, 2, 0],
          [0, 300, 4],
          null,
        ],
      },
    };
    final r = parseRoutes(d, trip()).current;
    final e = (await analyzeRoute(r, null, () => false))!;
    expect(e.coverage('surface'), closeTo(.5, .001));
    expect(e.segments.last.read('surface').state, Evidence.missing);
    expect(e.segments.first.association, Association.providerIndex);
    expect(e.coverage('lit'), 0);
  });
  test(
    'motorcycle bridge negatives and missing access remain distinct',
    () async {
      final d = result(bike: true);
      final step = d['features'][0]['properties']['legs'][0]['steps'][0];
      step['to_index'] = 2;
      step['bridge'] = false;
      final e = (await analyzeRoute(
        parseRoutes(d, trip(TravelMode.motorcycle)).current,
        null,
        () => false,
      ))!;
      expect(e.segments.last.read('bridge').state, Evidence.negative);
      expect(e.segments.last.read('motorcycle').state, Evidence.missing);
    },
  );
  test('corridor follows distance not vertex density and respects cap', () {
    const end = LatLng(14.1, 121);
    final r = RoadRoute(
      'r',
      'test',
      (from: start, to: end, mode: TravelMode.walking),
      [start, finish, end],
      11000,
      500,
      [],
    );
    expect(corridor(r).single.latitude, closeTo(14.05, .0001));
    expect(corridor(r, limit: 3).length, 3);
  });
  test('stale samples and outside coverage', () {
    final e = RouteEnvironment(road(), epoch, [
      parsed([feature('service.police')]),
    ], {});
    expect(e.proximity(0, help, epoch).state, Evidence.mapped);
    expect(
      e.proximity(0, help, epoch.add(const Duration(hours: 1))).state,
      Evidence.stale,
    );
    expect(e.proximity(0, PlaceGroup.public, epoch).state, Evidence.outside);
  });
  test('parallel, elevated and overlapping candidates withheld', () {
    for (final rows in [
      [way(1), way(2, shift: .00004)],
      [
        way(1),
        way(2, tags: {'layer': '1'}),
      ],
      [
        way(1, tags: {'bridge': 'yes'}),
      ],
      [
        way(1, tags: {'tunnel': 'yes'}),
      ],
    ]) {
      expect(
        RoadExtract({'elements': rows}).match(start, finish).read('lit').state,
        Evidence.ambiguous,
      );
    }
  });
  test('explicit unlit is distinct from unmapped sidewalk', () {
    final extract = RoadExtract({
      'elements': [way(2)],
    });
    final m = extract.match(finish, start);
    expect(m.id, 2);
    expect(m.read('lit').state, Evidence.negative);
    expect(m.read('sidewalk').state, Evidence.missing);
    expect(
      extract.match(start, finish, bridge: true).association,
      Association.ambiguous,
    );
    expect(
      () => RoadExtract({'remark': 'timeout', 'elements': []}),
      throwsFormatException,
    );
  });
  test('solar context handles Philippine midday and midnight', () {
    expect(solarElevation(start, DateTime.utc(2026, 6, 1, 4)), greaterThan(60));
    expect(solarElevation(start, DateTime.utc(2026, 6, 1, 16)), lessThan(-40));
  });
}
