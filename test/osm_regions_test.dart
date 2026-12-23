import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/services/environment.dart';
import 'package:guardme/services/osm_regions.dart';
import 'package:guardme/services/route_model.dart';
import 'package:latlong2/latlong.dart';

const start = LatLng(14.002, 121.002), end = LatLng(14.003, 121.002);
RoadRoute route([LatLng from = start, LatLng to = end]) => RoadRoute(
  'test',
  'test',
  (from: from, to: to, mode: TravelMode.walking),
  [from, to],
  100,
  90,
  [],
  extras: const {
    'surface': {
      'values': [
        [0, 1, 3],
      ],
    },
  },
);

class _Files extends CachingAssetBundle {
  final meta = <String, dynamic>{
    'id': 'Area',
    'snapshot': DateTime.now()
        .toUtc()
        .subtract(const Duration(days: 1))
        .toIso8601String(),
    'version': 1,
    'bounds': [121.0, 14.0, 121.005, 14.005],
  };
  int reads = 0;
  bool corrupt = false;
  @override
  Future<ByteData> load(String key) async {
    if (key.endsWith('index.json')) {
      return ByteData.sublistView(utf8.encode(jsonEncode({'Area': meta})));
    }
    reads++;
    final bytes = gzip.encode(
      utf8.encode(
        jsonEncode({
          ...meta,
          'records': [
            [
              1,
              {
                'highway': 'residential',
                'lit': 'no',
                'sidewalk': 'left',
                'surface': 'asphalt',
              },
              [140020000, 1210020000, 140030000, 1210020000],
            ],
            [
              2,
              {'highway': 'street_lamp'},
              [140022000, 1210020050],
            ],
            [
              3,
              {'highway': 'crossing'},
              [140029000, 1210020050],
            ],
            [
              4,
              {'highway': 'crossing'},
              [140029000, 1210030000],
            ],
          ],
        }),
      ),
    );
    if (corrupt) bytes[0] = 0;
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'offline package reuse preserves provider indices and separates nearby nodes',
    () async {
      final files = _Files();
      final loader = OsmRegions(bundle: files);
      for (var n = 0; n < 2; n++) {
        final e = (await analyzeRoute(
          route(),
          null,
          () => false,
          local: loader.enrich,
        ))!;
        final s = e.segments.single;
        expect(s.read('surface').value, 3);
        expect(s.local.read('surface').value, 'asphalt');
        expect(s.local.read('lit').state, Evidence.negative);
        expect(s.local.read('foot').state, Evidence.missing);
        expect(s.local.nearby, {2: 'street_lamp', 3: 'crossing'});
        expect(s.local.id, 1);
        expect(e.candidateCoverage, 1);
      }
      expect(files.reads, 1);
    },
  );
  test(
    'an edge leaving the box does not load a package or inherit observations',
    () async {
      final files = _Files();
      final e = (await analyzeRoute(
        route(start, const LatLng(14.008, 121.002)),
        null,
        () => false,
        local: OsmRegions(bundle: files).enrich,
      ))!;
      expect(e.segments.single.local.read('lit').state, Evidence.outside);
      expect(files.reads, 0);
    },
  );
  test('stale and future packages withhold data before reading', () async {
    for (final days in [-1, 91]) {
      final files = _Files();
      files.meta['snapshot'] = DateTime.now()
          .toUtc()
          .subtract(Duration(days: days))
          .toIso8601String();
      final e = (await analyzeRoute(
        route(),
        null,
        () => false,
        local: OsmRegions(bundle: files).enrich,
      ))!;
      expect(e.segments.single.local.read('lit').state, Evidence.stale);
      expect(files.reads, 0);
    }
  });
  test(
    'corruption evicts the failed package without losing route data',
    () async {
      final files = _Files()..corrupt = true;
      final loader = OsmRegions(bundle: files);
      final e = (await analyzeRoute(
        route(),
        null,
        () => false,
        local: loader.enrich,
      ))!;
      expect(e.coverage('surface'), 1);
      expect(e.segments.single.local.state, Evidence.failed);
      files.corrupt = false;
      await loader.enrich(e, () => false);
      expect(files.reads, 2);
      expect(e.segments.single.local.id, 1);
    },
  );
  test('obsolete local work cannot publish after route change', () async {
    var cancelled = false;
    final partial = <RouteEnvironment>[];
    final e = await analyzeRoute(
      route(),
      null,
      () => cancelled,
      onProgress: partial.add,
      local: (data, obsolete) async {
        cancelled = true;
      },
    );
    expect(e, isNull);
    expect(partial.single.pending, isTrue);
  });
  test('local failure does not remove provider coverage', () async {
    final e = (await analyzeRoute(
      route(),
      null,
      () => false,
      local: (data, obsolete) async => throw const FormatException(),
    ))!;
    expect(e.coverage('surface'), 1);
    expect(e.segments.single.local.state, Evidence.failed);
  });
  test(
    'all shipped assets are readable against their declared snapshot',
    () async {
      final index =
          jsonDecode(await rootBundle.loadString('assets/osm/index.json'))
              as Map;
      expect(index.length, greaterThanOrEqualTo(7));
      final regions = OsmRegions();
      for (final entry in index.entries) {
        final b = entry.value['bounds'] as List;
        final p = LatLng((b[1] + b[3]) / 2, (b[0] + b[2]) / 2);
        final r = route(p, LatLng(p.latitude + .0001, p.longitude));
        final e = RouteEnvironment(
          r,
          DateTime.parse(entry.value['snapshot']),
          [],
          {},
        )..segments.add(EnvironmentSegment(0, r.offsets.last));
        await regions.enrich(e, () => false);
        expect(e.segments.single.local.package, entry.key);
        expect(e.segments.single.local.state, isNull, reason: entry.key);
      }
    },
  );
}
