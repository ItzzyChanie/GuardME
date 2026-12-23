import 'dart:async';
import 'dart:math' as math;
import 'package:latlong2/latlong.dart';
import 'facilities.dart';
import 'route_model.dart';
import 'road_evidence.dart';
export 'road_evidence.dart' show Evidence, Association, Observation, missing;

// Approximate solar elevation from fractional year, equation of time and
// declination. Geographic context only, independent of phone time zone.
double solarElevation(LatLng p, DateTime time) {
  final t = time.toUtc();
  final minutes = t.hour * 60 + t.minute;
  final day = t.difference(DateTime.utc(t.year)).inDays;
  final g = 2 * math.pi / 365 * (day + minutes / 1440 - .5);
  final eq =
      229.18 *
      (.000075 +
          .001868 * math.cos(g) -
          .032077 * math.sin(g) -
          .014615 * math.cos(2 * g) -
          .040849 * math.sin(2 * g));
  final dec =
      .006918 -
      .399912 * math.cos(g) +
      .070257 * math.sin(g) -
      .006758 * math.cos(2 * g) +
      .000907 * math.sin(2 * g) -
      .002697 * math.cos(3 * g) +
      .00148 * math.sin(3 * g);
  final angle = ((minutes + eq + 4 * p.longitude) / 4 - 180) * math.pi / 180;
  final lat = p.latitude * math.pi / 180;
  return math.asin(
        (math.sin(lat) * math.sin(dec) +
                math.cos(lat) * math.cos(dec) * math.cos(angle))
            .clamp(-1, 1),
      ) *
      180 /
      math.pi;
}

class EnvironmentSegment {
  EnvironmentSegment(this.index, this.length);
  final int index;
  final double length;
  final values = <String, Observation>{};
  // Local OSM candidates are distinct from provider-indexed observations.
  RoadEvidence local = const RoadEvidence(
    Association.unknown,
    state: Evidence.outside,
  );
  Observation read(String key) => values[key] ?? missing;
  Association get association =>
      values.isEmpty ? Association.unknown : Association.providerIndex;
}

// Split by distance along geometry. A fixed cap limits automatic disclosure
// and traffic. Identical or overlapping centers share the Places cache.
Iterable<LatLng> corridor(RoadRoute r, {int limit = 1}) sync* {
  final count = math.min(limit, (r.offsets.last / 1200).ceil());
  var i = 1;
  for (var j = 0; j < count; j++) {
    final x = (j + .5) * r.offsets.last / count;
    while (i < r.offsets.length - 1 && r.offsets[i] < x) {
      i++;
    }
    final a = r.points[i - 1], b = r.points[i];
    final t = (x - r.offsets[i - 1]) / (r.offsets[i] - r.offsets[i - 1]);
    yield LatLng(
      a.latitude + (b.latitude - a.latitude) * t,
      a.longitude + (b.longitude - a.longitude) * t,
    );
  }
}

class RouteEnvironment {
  RouteEnvironment(
    this.route,
    this.time,
    this.samples,
    this.failures, {
    this.pending = false,
  });
  final bool pending;
  final RoadRoute route;
  final DateTime time;
  final List<PlaceSample> samples;
  final Set<PlaceGroup> failures;
  DateTime? get verified => null;
  late final sunDegrees = solarElevation(corridor(route).first, time);
  final segments = <EnvironmentSegment>[];
  double get candidateCoverage =>
      segments
          .where((s) => s.local.association == Association.geographicCandidate)
          .fold<double>(0, (total, s) => total + s.length) /
      route.offsets.last;

  String get localStatus {
    if (segments.any((s) => s.local.state == null)) {
      return 'Local OSM · possible road matches on ${(candidateCoverage * 100).round()}% of route';
    }
    if (segments.any((s) => s.local.state == Evidence.failed)) {
      return 'Local OSM data unavailable';
    }
    if (segments.any((s) => s.local.state == Evidence.stale)) {
      return 'Local OSM data expired';
    }
    return '';
  }

  // Only count complete edges inside a sampled disk. A positive observation
  // means mapped POIs nearby, never confirmed service or live crowds.
  Observation proximity(int i, PlaceGroup group, DateTime now) {
    final a = route.points[i], b = route.points[i + 1];
    for (final s in samples.where((s) => s.group == group)) {
      if (meters(s.center, a) > s.radius || meters(s.center, b) > s.radius) {
        continue;
      }
      if (s.stale(now)) return (state: Evidence.stale, value: null);
      final nearby = <String, double>{};
      for (final f in s.items) {
        final distance = math.min(meters(a, f.point), meters(b, f.point));
        if (distance <= (group == PlaceGroup.assistance ? 500 : 150)) {
          nearby[f.id] = distance;
        }
      }
      return nearby.isEmpty ? missing : (state: Evidence.mapped, value: nearby);
    }
    return (
      state: failures.contains(group) ? Evidence.failed : Evidence.outside,
      value: null,
    );
  }

  double coverage(String key) =>
      segments
          .where(
            (s) => [
              Evidence.mapped,
              Evidence.negative,
            ].contains(s.read(key).state),
          )
          .fold<double>(0, (d, s) => d + s.length) /
      route.offsets.last;
}

Future<RouteEnvironment?> analyzeRoute(
  RoadRoute r,
  Places? places,
  bool Function() obsolete, {
  Future<void> Function(RouteEnvironment, bool Function())? local,
  void Function(RouteEnvironment)? onProgress,
}) async {
  final samples = <PlaceSample>[], failures = <PlaceGroup>{};
  final result = RouteEnvironment(r, DateTime.now().toUtc(), samples, failures);
  final edges = result.segments;
  // Avoid unbounded allocation or work on long, malformed responses.
  if (r.points.length > 25000) return null;
  for (var i = 0; i < r.points.length - 1; i++) {
    edges.add(EnvironmentSegment(i, r.offsets[i + 1] - r.offsets[i]));
    if (i % 512 == 511) {
      await Future<void>.delayed(Duration.zero);
      if (obsolete()) return null;
    }
  }
  var budget = edges.length * 18;
  void add(dynamic start, dynamic end, String key, dynamic value) {
    if (start is! int ||
        end is! int ||
        start < 0 ||
        end > edges.length ||
        end <= start ||
        !(value is bool || value is String || value is num) ||
        value == '' ||
        value == 'unknown') {
      return;
    }
    if (r.extras.isNotEmpty && (value is! int || value <= 0)) return;
    if ((budget -= end - start) < 0) return;
    for (var i = start; i < end; i++) {
      final old = edges[i].values[key];
      edges[i].values[key] = old != null && old.value != value
          ? (state: Evidence.ambiguous, value: null)
          : (
              state: value == false || value == 'no'
                  ? Evidence.negative
                  : Evidence.mapped,
              value: value,
            );
    }
  }

  for (final key in [
    'surface',
    'waytype',
    'waycategory',
    'roadaccessrestrictions',
  ]) {
    final extra = r.extras[key];
    if (extra is! Map || extra['values'] is! List) continue;
    for (final row in (extra['values'] as List).take(edges.length)) {
      if (row is List && row.length == 3) add(row[0], row[1], key, row[2]);
    }
  }
  if (r.trip.mode == TravelMode.motorcycle) {
    for (final road in r.roads) {
      for (final key in [
        'name',
        'surface',
        'road_class',
        'lane_count',
        'speed_limit',
        'traversability',
        'bridge',
        'tunnel',
        'toll',
      ]) {
        add(road['from_index'], road['to_index'], key, road[key]);
      }
    }
  }
  void publish() {
    if (onProgress == null || obsolete()) return;
    onProgress(
      RouteEnvironment(
        r,
        result.time,
        List.of(samples),
        Set.of(failures),
        pending: true,
      )..segments.addAll(edges),
    );
  }

  Future<void> loadLocal() async {
    if (local == null || obsolete()) return;
    try {
      await local(result, obsolete);
    } catch (_) {
      for (final edge in edges) {
        edge.local = const RoadEvidence(
          Association.unknown,
          state: Evidence.failed,
        );
      }
    }
    if (places != null && result.localStatus.isNotEmpty) publish();
  }

  publish();
  final lookup = loadLocal();
  if (places != null) {
    for (final p in corridor(r)) {
      if (obsolete()) return null;
      Future<void> sample(PlaceGroup g) async {
        try {
          samples.add(await places.find(p, g));
        } catch (_) {
          failures.add(g);
        }
      }

      // Don't queue the second page behind an entire network timeout.
      // Keep the shared 500 ms spacing and allow rapid switches to cancel.
      final first = sample(PlaceGroup.assistance);
      await first.timeout(const Duration(milliseconds: 500), onTimeout: () {});
      if (obsolete()) return null;
      await Future.wait([first, sample(PlaceGroup.public)]);
    }
  }
  await lookup;
  return obsolete() ? null : result;
}
