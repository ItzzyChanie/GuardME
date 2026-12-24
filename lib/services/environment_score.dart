import 'dart:math' as math;
import 'package:latlong2/latlong.dart';
import 'environment.dart';
import 'facilities.dart';
import 'route_model.dart';

/// Transparent preference model, not a probability or a prediction of harm.
/// Each signal is between -1 and 1. Unknown signals add no points or support.
class EnvironmentScore {
  const EnvironmentScore(this.points, this.support, this.period, this.effects);
  final int? points;
  final int support;
  final String period;
  final Map<String, double> effects;
}

double? _surface(Object? value) => switch (value) {
  1 || 3 || 4 || 'paved_smooth' => .8,
  14 || 'paved_rough' => .2,
  8 || 'compacted' => -.2,
  2 || 10 || 11 || 12 || 15 || 17 || 'dirt' || 'gravel' || 'path' => -.7,
  13 || 'impassable' => -1,
  _ => null,
};

double? _type(TravelMode mode, Object? value) => switch (mode) {
  TravelMode.walking => switch (value) {
    7 => 1,
    4 => .4,
    3 => .2,
    2 => -.3,
    1 => -.7,
    5 || 8 => -.2,
    10 => -1,
    _ => null,
  },
  TravelMode.driving => switch (value) {
    1 || 2 => .5,
    3 => .2,
    5 => -.8,
    10 => -1,
    _ => null,
  },
  TravelMode.motorcycle => switch (value) {
    'secondary' || 'tertiary' || 'residential' => .4,
    'service_other' || 'unclassified' => 0,
    'primary' || 'trunk' => -.2,
    _ => null,
  },
};

EnvironmentScore estimateEnvironment(
  RouteEnvironment data,
  List<PlaceSample> samples,
  DateTime departure,
) {
  final route = data.route;
  final mode = route.trip.mode;
  final walking = mode == TravelMode.walking;
  final bike = mode == TravelMode.motorcycle;
  final total = route.offsets.last;
  final impacts = <String, double>{};
  double supported = 0, possible = 0, roadLength = 0;
  void add(String name, double? signal, double weight) {
    possible += weight;
    if (signal == null) return;
    supported += weight;
    impacts[name] = (impacts[name] ?? 0) + signal * weight;
  }

  for (final edge in data.segments) {
    Object? field(String key) {
      final v = edge.read(key);
      return v.state == Evidence.mapped ? v.value : null;
    }

    final type = _type(mode, field(bike ? 'road_class' : 'waytype'));
    final surface = _surface(field('surface'));
    final share = edge.length / total;
    if (type != null || surface != null) roadLength += share;
    add(
      'Road type',
      type,
      share *
          (walking
              ? 30
              : bike
              ? 15
              : 20),
    );
    add(
      'Surface',
      surface,
      share *
          (walking
              ? 15
              : bike
              ? 40
              : 35),
    );
  }

  // Bounded equal-distance sampling keeps long routes independent of POI count
  // per vertex. The same search disks are used for every alternative.
  const count = 32;
  var end = 1, nights = 0;
  final recent = samples.where((s) => !s.stale(departure)).toList();
  for (var j = 0; j < count; j++) {
    final fraction = (j + .5) / count;
    final offset = total * fraction;
    while (end < route.offsets.length - 1 && route.offsets[end] < offset) {
      end++;
    }
    final a = route.points[end - 1], b = route.points[end];
    final t =
        (offset - route.offsets[end - 1]) /
        (route.offsets[end] - route.offsets[end - 1]);
    final point = LatLng(
      a.latitude + (b.latitude - a.latitude) * t,
      a.longitude + (b.longitude - a.longitude) * t,
    );
    final passage = departure.add(
      Duration(seconds: (route.seconds * fraction).round()),
    );
    final night = solarElevation(point, passage) < 0;
    if (night) nights++;
    final local = data.segments.elementAtOrNull(end - 1)?.local;
    final stamp = local?.snapshot;
    Object? tag(String key) {
      if (local == null ||
          local.association != Association.geographicCandidate ||
          stamp == null ||
          departure.isBefore(stamp) ||
          departure.difference(stamp).inDays >= 90) {
        return null;
      }
      return local.read(key).value;
    }

    if (walking) {
      add('Mapped sidewalk', switch (tag('sidewalk')) {
        'yes' || 'both' => 1,
        'left' || 'right' => .5,
        'no' => -1,
        _ => null,
      }, 10 / count);
    }
    if (night) {
      add('Mapped lighting', switch (tag('lit')) {
        'yes' => 1,
        'no' => -1,
        _ => null,
      }, (walking ? 18 : 10) / count);
    }
    double? proximity(PlaceGroup group, double radius) {
      double? best;
      for (final s in recent) {
        if (s.group != group || meters(s.center, point) > s.radius) continue;
        for (final item in s.items) {
          final d = meters(item.point, point);
          if (d < radius) best = math.max(best ?? 0.0, 1 - d / radius);
        }
      }
      return best;
    }

    add('Assistance nearby', proximity(PlaceGroup.assistance, 500), 12 / count);
    // Opening hours and staffing are not verified. Reduce the public-place
    // contribution after sunset without treating missing hours as closure.
    add(
      'Public places',
      proximity(PlaceGroup.public, 150),
      (walking ? 10 : 5) * (night ? .5 : 1) / count,
    );
  }
  final period = nights == 0
      ? 'Day'
      : nights == count
      ? 'Night'
      : 'Day & night';
  final support = possible == 0
      ? 0
      : (100 * supported / possible).round().clamp(0, 100);
  // Fixed scale keeps an unknown night-lighting tag neutral.
  final effects = {for (final e in impacts.entries) e.key: e.value * .625};
  final score = 50 + effects.values.fold<double>(0, (a, b) => a + b);
  return EnvironmentScore(
    roadLength < .5 - 1e-9 || support < 25 ? null : score.round().clamp(0, 100),
    support,
    period,
    effects,
  );
}

List<int> rankedRoutes(RouteChoices options, List<EnvironmentScore?> scores) {
  final indices = List.generate(options.routes.length, (i) => i);
  return indices..sort((a, b) {
    final first = scores[a]?.points, second = scores[b]?.points;
    final byScore = (second ?? -1).compareTo(first ?? -1);
    if (byScore != 0) return byScore;
    final byTime = options.routes[a].seconds.compareTo(
      options.routes[b].seconds,
    );
    return byTime != 0 ? byTime : a.compareTo(b);
  });
}
