import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:guardme/features/map_preview.dart';
import 'package:guardme/services/map_client.dart';
import 'package:guardme/services/safety_location.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

class _Gps extends LocationProvider {
  bool active = true;
  LocationPermission access = LocationPermission.whileInUse;
  @override
  Future<bool> enabled() async => active;
  @override
  Future<LocationPermission> permission() async => access;
  @override
  Future<LocationAccuracyStatus> precision() async =>
      LocationAccuracyStatus.precise;
  @override
  Future<Position?> last() async => null;
  @override
  Stream<Position> positions() => Stream.value(
    Position(
      longitude: 121.01,
      latitude: 14.58,
      timestamp: DateTime.now().subtract(const Duration(seconds: 1)),
      accuracy: 25,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    ),
  );
}

void main() {
  test('adaptive delay avoids prefixes while retaining fast edits', () {
    // Ten edits from the third character on, with a pause after the last.
    for (final gap in [130, 250, 320, 450]) {
      final oldCount = 1 + (gap >= 220 ? 9 : 0);
      final count = 1 + (gap >= suggestionDelay(gap).inMilliseconds ? 9 : 0);
      expect(count, lessThanOrEqualTo(oldCount));
      expect(count, gap == 450 ? 10 : 1);
    }
  });

  test(
    'tile starts accept a small burst and enforce the rolling limit',
    () async {
      final budget = MapBudget();
      final clock = Stopwatch()..start();
      final times = <int>[];
      await Future.wait(
        List.generate(11, (_) async {
          await budget.reserve(true, () => false);
          times.add(clock.elapsedMilliseconds);
        }),
      );
      expect(times[4] - times.first, greaterThanOrEqualTo(195));
      expect(times.last - times.first, greaterThanOrEqualTo(995));
      expect(budget.credits, 2.75);
    },
  );
  test(
    'HTTP failures have safe, distinct messages and do not retry denials',
    () async {
      for (final (code, body, message) in [
        (401, '', 'key rejected'),
        (403, 'access denied', 'restrictions'),
        (403, 'Invalid API key', 'key rejected'),
        (429, 'quota exceeded', 'quota exhausted'),
        (429, 'too many requests', 'Too many map requests'),
        (503, 'maintenance', 'temporarily unavailable'),
        (504, '', 'timed out'),
        (200, 'broken', 'Unexpected search response'),
        (200, '{"results":[{}]}', 'No usable coordinates'),
      ]) {
        var calls = 0;
        final client = MapClient(
          'test',
          budget: MapBudget(),
          transport: MockClient((_) async {
            calls++;
            return http.Response(body, code);
          }),
        );
        addTearDown(client.close);
        await expectLater(
          client.search('Manila', const LatLng(14, 121)),
          throwsA(
            isA<MapFailure>().having(
              (e) => e.message,
              'failure',
              contains(message),
            ),
          ),
        );
        expect(calls, code >= 500 ? 2 : 1);
      }
    },
  );

  test('empty results are valid and distinct from socket failures', () async {
    var first = true;
    final client = MapClient(
      'test',
      budget: MapBudget(),
      transport: MockClient((_) async {
        if (first) {
          first = false;
          return http.Response('{"results":[]}', 200);
        }
        throw const SocketException('unreachable');
      }),
    );
    addTearDown(client.close);
    expect(await client.search('unknown', const LatLng(14, 121)), isEmpty);
    await expectLater(
      client.search('Manila', const LatLng(14, 121)),
      throwsA(
        isA<MapFailure>().having(
          (e) => e.message,
          'failure',
          contains('Cannot reach'),
        ),
      ),
    );
  });

  test(
    'rate-limit cooldown is shared and does not consume another credit',
    () async {
      final budget = MapBudget();
      final client = MapClient(
        'test',
        budget: budget,
        transport: MockClient(
          (_) async =>
              http.Response('rate limit', 429, headers: {'retry-after': '60'}),
        ),
      );
      addTearDown(client.close);
      await expectLater(
        client.search('Manila', const LatLng(14, 121)),
        throwsA(isA<MapFailure>()),
      );
      expect(
        () => budget.charge(
          true,
          DateTime.now().toUtc().add(const Duration(seconds: 55)),
        ),
        throwsA(isA<MapFailure>()),
      );
      expect(budget.credits, 1);
      budget.charge(
        true,
        DateTime.now().toUtc().add(const Duration(seconds: 61)),
      );
    },
  );
  test(
    'warnings follow the visible tiles through pan, pinch and world wrap',
    () {
      MapCamera camera(double longitude, double zoom) => MapCamera(
        crs: const Epsg3857(),
        center: LatLng(0, longitude),
        zoom: zoom,
        rotation: 0,
        nonRotatedSize: const Size(360, 640),
      );
      const tile = TileCoordinates(2, 2, 3);
      expect(isTileVisible(camera(0, 3), tile), isTrue);
      expect(isTileVisible(camera(0, 3.4), tile), isTrue);
      expect(isTileVisible(camera(0, 3.6), tile), isFalse);
      expect(isTileVisible(camera(-50, 3), tile), isFalse);
      expect(
        isTileVisible(camera(179, 3), const TileCoordinates(0, 2, 3)),
        isTrue,
      );
    },
  );
  final tile = Uri.parse(
    'https://maps.geoapify.com/v1/tile/osm-bright/5/26/14.png',
  );
  test(
    'standard-resolution fallback preserves XYZ and avoids stale validators',
    () async {
      final paths = <String>[];
      final client = MapClient(
        'test',
        budget: MapBudget(),
        transport: MockClient((request) async {
          paths.add(request.url.path);
          if (paths.length == 1) return http.Response('', 503);
          expect(request.headers.containsKey('if-none-match'), isFalse);
          return http.Response.bytes(
            TileProvider.transparentImage,
            200,
            headers: {'etag': 'standard'},
          );
        }),
      );
      addTearDown(client.close);
      final result = await client.get(
        tile.replace(path: tile.path.replaceFirst('.png', '@2x.png')),
        headers: {'if-none-match': 'high'},
      );
      expect(paths, ['/v1/tile/osm-bright/5/26/14@2x.png', tile.path]);
      expect(result.headers.containsKey('etag'), isFalse);
      expect(client.budget.credits, .5);
    },
  );
  test(
    'temporary errors and partial PNGs recover without caching broken bytes',
    () async {
      var calls = 0;
      final client = MapClient(
        'test',
        budget: MapBudget(),
        transport: MockClient((request) async {
          expect(request.headers['if-none-match'], 'previous');
          return switch (++calls) {
            1 => http.Response('', 503),
            2 => http.Response.bytes(
              TileProvider.transparentImage.sublist(0, 50),
              200,
            ),
            _ => http.Response.bytes(TileProvider.transparentImage, 200),
          };
        }),
      );
      addTearDown(client.close);
      final response = await client.get(
        tile,
        headers: {'if-none-match': 'previous'},
      );
      expect(response.bodyBytes, TileProvider.transparentImage);
      expect(response.request!.url, tile);
      expect(client.budget.credits, .75);
    },
  );

  test('offline tiles stop after two retries', () async {
    final client = MapClient(
      'test',
      budget: MapBudget(),
      transport: MockClient((_) async {
        throw http.ClientException('offline');
      }),
    );
    addTearDown(client.close);
    await expectLater(client.get(tile), throwsA(isA<MapFailure>()));
    expect(client.budget.credits, .75);
  });

  test('obsolete tiles stop before the next attempt', () async {
    final abort = Completer<void>();
    final client = MapClient(
      'test',
      budget: MapBudget(),
      transport: MockClient((_) async {
        abort.complete();
        throw http.ClientException('cancelled');
      }),
    );
    addTearDown(client.close);
    await expectLater(
      client.send(
        http.AbortableRequest('GET', tile, abortTrigger: abort.future),
      ),
      throwsA(isA<http.RequestAbortedException>()),
    );
    expect(client.budget.credits, .25);
  });

  test(
    'cached 304, missing tiles, access denial and quotas are never retried',
    () async {
      for (final code in [304, 404, 401, 403, 429]) {
        final client = MapClient(
          'test',
          budget: MapBudget(),
          transport: MockClient((_) async => http.Response('', code)),
        );
        addTearDown(client.close);
        if (code == 304) {
          expect((await client.get(tile)).statusCode, 304);
        } else {
          await expectLater(client.get(tile), throwsA(isA<MapFailure>()));
        }
        expect(client.budget.credits, .25);
      }
    },
  );

  const center = LatLng(14.5812, 121.014);
  test('related suggestions are immediate, scoped to the map and expire', () {
    var now = DateTime.utc(2026, 12, 22);
    final cache = SuggestionCache(now: () => now);
    const hall = (label: 'City Hall, Manila', point: center);
    cache.remember('city', center, [hall, (label: 'City Park', point: center)]);
    final narrowed = cache.lookup('City H', center);
    expect(narrowed.exact, isFalse);
    expect(narrowed.places, [hall]);
    expect(cache.lookup('cit', center).places, hasLength(2));
    expect(cache.lookup('city', const LatLng(10, 123)).places, isEmpty);
    now = now.add(const Duration(minutes: 5));
    expect(cache.lookup('city', center).places, isEmpty);
  });

  test(
    'repeat autocomplete avoids charges and closing Map clears suggestions',
    () async {
      final client = MapClient(
        'test',
        budget: MapBudget(),
        transport: MockClient(
          (_) async => http.Response(
            '{"results":[{"formatted":"City Hall","lat":7,"lon":125}]}',
            200,
          ),
        ),
      );
      final first = await client.search('City Hall', center);
      expect(await client.search('  CITY  hall ', center), first);
      expect(client.budget.credits, 1);
      client.close();
      expect(client.suggestions.lookup('City Hall', center).places, isEmpty);
    },
  );

  test('cache is bounded, skips empty results and limits preview to five', () {
    final cache = SuggestionCache();
    for (var i = 0; i < 25; i++) {
      cache.remember('park $i', center, [(label: 'Park $i', point: center)]);
    }
    cache.remember('park', center, []);
    expect(cache.lookup('park 0', center).exact, isFalse);
    expect(cache.lookup('park', center).exact, isFalse);
    expect(cache.lookup('park', center).places, hasLength(5));
  });
  test('one transient search failure recovers automatically', () async {
    var calls = 0;
    final client = MapClient(
      'test',
      budget: MapBudget(),
      transport: MockClient((_) async {
        if (++calls == 1) throw TimeoutException('slow response');
        return http.Response(
          '{"results":[{"formatted":"City Hall","lat":7,"lon":125}]}',
          200,
        );
      }),
    );
    addTearDown(client.close);
    expect(
      (await client.search('City Hall', center)).single.label,
      'City Hall',
    );
    expect(client.budget.credits, 2);
  });

  test('autocomplete can start while tile requests are queued', () async {
    final budget = MapBudget();
    final order = <String>[];
    for (var i = 0; i < 4; i++) {
      await budget.reserve(true, () => false);
    }
    final nextTile = budget
        .reserve(true, () => false)
        .then((_) => order.add('tile'));
    await budget.reserve(false, () => false);
    order.add('search');
    await nextTile;
    expect(order, ['search', 'tile']);
  });
  test(
    'PH autocomplete sends only search and rounded viewport, discards invalid rows',
    () async {
      final requests = <Uri>[];
      final budget = MapBudget();
      final client = MapClient(
        'test',
        budget: budget,
        transport: MockClient((request) async {
          requests.add(request.url);
          return http.Response(
            '{"results":[{"formatted":"Test street","lat":14,"lon":121},{"formatted":"Bad","lat":99,"lon":123},{}]}',
            200,
          );
        }),
      );
      addTearDown(client.close);
      expect(await client.search('ab', center), isEmpty);
      final results = await client.search('  A & B ', center);
      expect(requests.single.queryParameters, {
        'text': 'A & B',
        'limit': '5',
        'filter': 'countrycode:ph',
        'bias': 'proximity:121.01,14.58',
        'apiKey': 'test',
        'format': 'json',
        'lang': 'en',
      });
      expect(results.single.label, 'Test street');
      expect(budget.credits, 1);
    },
  );

  test('quota errors pause subsequent requests', () async {
    var calls = 0;
    final client = MapClient(
      'test',
      budget: MapBudget(),
      transport: MockClient((_) async {
        calls++;
        return http.Response('', 429);
      }),
    );
    addTearDown(client.close);
    for (var i = 0; i < 2; i++) {
      await expectLater(
        client.search('Manila', center),
        throwsA(isA<MapFailure>()),
      );
    }
    expect(calls, 1);
  });

  test('offline exceptions do not expose the authenticated URL', () async {
    final client = MapClient(
      'test',
      budget: MapBudget(),
      transport: MockClient(
        (r) async => throw http.ClientException(r.url.toString()),
      ),
    );
    addTearDown(client.close);
    await expectLater(
      client.search('Manila', center),
      throwsA(
        isA<MapFailure>().having(
          (e) => e.message,
          'safe message',
          isNot(contains('apiKey')),
        ),
      ),
    );
  });

  test('local budget counts raster tiles, caps and resets', () {
    final budget = MapBudget();
    final today = DateTime.utc(2026, 12, 1);
    for (var i = 0; i < 10000; i++) {
      budget.charge(true, today);
    }
    expect(budget.credits, 2500);
    expect(() => budget.charge(false, today), throwsA(isA<MapFailure>()));
    budget.charge(false, today.add(const Duration(days: 1)));
    expect(budget.credits, 1);
  });

  testWidgets(
    'GPS marker, zoom, pan, recenter, disabled GPS and permission denial',
    (tester) async {
      final gps = _Gps();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapPreview(client: MapClient(''), provider: gps),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final camera = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      expect(camera.camera.zoom, 16);
      final field = tester.state(find.byType(EditableText));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(EditableText)), same(field));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.circle), findsOneWidget);
      await tester.tap(find.byTooltip('Zoom out'));
      await tester.pumpAndSettle();
      expect(camera.camera.zoom, 15);
      await tester.drag(find.byType(FlutterMap), const Offset(100, 0));
      await tester.pumpAndSettle();
      expect(camera.camera.center.longitude, isNot(closeTo(121.01, .0001)));
      Future<void> recenter() async {
        await tester.tap(find.byTooltip('Recenter'));
        await tester.pumpAndSettle();
      }

      await recenter();
      expect(camera.camera.center.longitude, closeTo(121.01, .0001));
      gps.active = false;
      await recenter();
      expect(find.text('Location is turned off.'), findsOneWidget);
      expect(find.byIcon(Icons.circle), findsNothing);
      gps.active = true;
      gps.access = LocationPermission.deniedForever;
      await recenter();
      expect(find.text('Location permission blocked.'), findsOneWidget);
      expect(find.text('Environmental score unavailable'), findsOneWidget);
    },
  );
}
