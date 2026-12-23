// Offline research only. flutter test --no-pub tool/part5d_replay.dart
// Reads private pilot files in ignored build/. No keys, logs of routes or network.
import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:guardme/services/facilities.dart';
import 'package:guardme/services/environment.dart';
import 'package:guardme/services/road_evidence.dart';
import 'package:guardme/services/route_model.dart';
import 'package:guardme/services/routing.dart';
import 'package:guardme/services/osm_regions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('private pilot aggregate measurements', () async {
    final regions = OsmRegions();
    for (final (name, mode, a, b) in [
      (
        'Manila',
        TravelMode.walking,
        const LatLng(14.5846, 120.9823),
        const LatLng(14.5856, 120.9883),
      ),
      (
        'Cebu',
        TravelMode.driving,
        const LatLng(10.3096, 123.8953),
        const LatLng(10.314994, 123.899627),
      ),
      (
        'Davao',
        TravelMode.motorcycle,
        const LatLng(7.0656, 125.6083),
        const LatLng(7.065114, 125.605387),
      ),
      (
        'Baguio',
        TravelMode.walking,
        const LatLng(16.4121, 120.5955),
        const LatLng(16.4131, 120.6015),
      ),
      (
        'LosBanos',
        TravelMode.driving,
        const LatLng(14.1665, 121.2403),
        const LatLng(14.1675, 121.2463),
      ),
      (
        'Bohol',
        TravelMode.motorcycle,
        const LatLng(9.795, 124.115),
        const LatLng(9.796, 124.121),
      ),
      (
        'ManilaWalk',
        TravelMode.walking,
        const LatLng(14.5846, 120.9823),
        const LatLng(14.5797295, 120.9824103),
      ),
    ]) {
      File file(String suffix) => File('build/$name$suffix.json');
      final stats = <String, Object>{};
      for (final g in PlaceGroup.values) {
        final f = file(g.index.toString());
        if (!f.existsSync()) continue;
        final bytes = f.readAsBytesSync();
        final watch = Stopwatch()..start();
        final sample = parsePlaces(bytes, a, 1000, g, DateTime.now().toUtc());
        final us = watch.elapsedMicroseconds;
        final size = utf8
            .encode(
              jsonEncode([
                for (final p in sample.items)
                  [
                    p.id,
                    p.kind.name,
                    p.point.latitude,
                    p.point.longitude,
                    p.name,
                    p.address,
                    p.phone,
                    p.hours,
                  ],
              ]),
            )
            .length;
        stats[g.name] = '${sample.items.length} / $size B / $us us';
      }
      final path = file(name == 'ManilaWalk' ? '' : 'R');
      if (!path.existsSync()) {
        stdout.writeln('$name $stats');
        continue;
      }
      final data = jsonDecode(path.readAsStringSync());
      final trip = (from: a, to: b, mode: mode);
      RoadRoute r;
      try {
        r = parseRoutes(data, trip).routes.first;
      } on RouteFailure catch (e) {
        stats['rejected'] = e.message;
        final points = data['features'][0]['geometry']['coordinates'][0];
        LatLng pt(List p) => LatLng(p[1], p[0]);
        r = parseRoutes(data, (
          from: pt(points.first),
          to: pt(points.last),
          mode: mode,
        )).routes.first;
      }
      final timer = Stopwatch()..start();
      final e = (await analyzeRoute(r, null, () => false))!;
      stats['normalizeUs'] = timer.elapsedMicroseconds;
      stats['meters'] = r.offsets.last.round();
      timer.reset();
      await regions.enrich(e, () => false);
      stats['localUs'] = timer.elapsedMicroseconds;
      String percent(bool Function(EnvironmentSegment) include) =>
          (e.segments.where(include).fold<double>(0, (v, s) => v + s.length) *
                  100 /
                  r.offsets.last)
              .toStringAsFixed(1);
      stats['candidate'] = percent(
        (s) => s.local.association == Association.geographicCandidate,
      );
      stats['ambiguous'] = percent(
        (s) => s.local.association == Association.ambiguous,
      );
      stats['outside'] = percent((s) => s.local.state == Evidence.outside);
      stats['failed'] = percent(
        (s) =>
            s.local.state == Evidence.failed || s.local.state == Evidence.stale,
      );
      for (final field in [
        'lit',
        'sidewalk',
        'access',
        'foot',
        'motorcycle',
        'surface',
        'motor_vehicle',
      ]) {
        stats['osm-$field'] = percent((s) => s.local.read(field).value != null);
      }
      stats['litYes'] = percent((s) => s.local.read('lit').value == 'yes');
      stats['litNo'] = percent((s) => s.local.read('lit').value == 'no');
      stats['sideAny'] = percent(
        (s) => [
          'sidewalk',
          'sidewalk:left',
          'sidewalk:right',
          'sidewalk:both',
        ].any((key) => s.local.read(key).value != null),
      );
      final nodes = {for (final s in e.segments) ...s.local.nearby};
      for (final k in ['street_lamp', 'crossing']) {
        stats['near-$k'] = nodes.values.where((v) => v == k).length;
      }
      for (final key in [
        'surface',
        'road_class',
        'waytype',
        'roadaccessrestrictions',
        'traversability',
      ]) {
        stats[key] = (100 * e.coverage(key)).toStringAsFixed(1);
      }
      if (file('O').existsSync()) {
        final raw = jsonDecode(file('O').readAsStringSync());
        timer.reset();
        final extract = RoadExtract(raw);
        final sums = <String, double>{};
        for (final s in e.segments) {
          final m = extract.match(
            r.points[s.index],
            r.points[s.index + 1],
            bridge: s.read('bridge').value as bool?,
            tunnel: s.read('tunnel').value as bool?,
          );
          void count(String k) => sums[k] = (sums[k] ?? 0) + s.length;
          count(m.association.name);
          for (final k in [
            'lit',
            'sidewalk',
            'foot',
            'motorcycle',
            'access',
            'surface',
            'highway',
          ]) {
            if (m.read(k).value != null) count(k);
          }
          if (m.read('highway').value == 'footway' ||
              m.read('footway').value != null) {
            count('ped');
          }
        }
        stats['matchUs'] = timer.elapsedMicroseconds;
        stats['OSM'] = sums.map(
          (k, v) => MapEntry(k, (v * 100 / r.offsets.last).toStringAsFixed(1)),
        );
        for (final k in ['street_lamp', 'crossing']) {
          stats[k] = extract.nodes.where((n) => n.type == k).length;
        }
      }
      stdout.writeln('$name $stats');
    }
  });
}
