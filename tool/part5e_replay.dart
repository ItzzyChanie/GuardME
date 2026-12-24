// Offline pilot. Only outputs aggregates for the public Part 5D test cases.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/services/route_model.dart';
import 'package:guardme/services/routing.dart';
import 'package:guardme/services/route_comparison.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('compare available pilot routes without new requests', () async {
    var total = 0;
    final thresholds = {70: 0, 80: 0, 90: 0};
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
      final suffix = name == 'ManilaWalk' ? '' : 'R';
      final file = File('build/$name$suffix.json');
      if (!file.existsSync()) continue;
      final RouteChoices options;
      try {
        options = parseRoutes(jsonDecode(file.readAsStringSync()), (
          from: a,
          to: b,
          mode: mode,
        ));
      } on RouteFailure {
        stdout.writeln('$name excluded by route checks');
        continue;
      }
      final rows = await compareRoutes(options, () => false);
      expect(rows.length, options.routes.length);
      for (final row in rows) {
        total++;
        if (row == null) continue;
        for (final pct in thresholds.keys.toList()) {
          if (row.surface.fraction >= pct / 100 &&
              row.type.fraction >= pct / 100) {
            thresholds[pct] = thresholds[pct]! + 1;
          }
        }
        String summary(AttributeCoverage c) =>
            '${(100 * c.fraction).toStringAsFixed(1)}% gap ${c.longestGap.round()}m';
        stdout.writeln(
          '$name surface ${summary(row.surface)} type ${summary(row.type)}',
        );
      }
    }
    stdout.writeln('Routes $total with both fields at thresholds $thresholds');
  });
}
