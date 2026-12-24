import 'environment.dart';
import 'route_model.dart';

/// Describes recorded attributes along the geometry. Nothing here estimates
/// road quality, access, or the probability of harm.
class AttributeCoverage {
  const AttributeCoverage(
    this.recordedMeters,
    this.totalMeters,
    this.longestGap,
  );
  final double recordedMeters, totalMeters, longestGap;

  double get fraction => (recordedMeters / totalMeters).clamp(0, 1);

  static AttributeCoverage measure(RouteEnvironment data, String key) {
    final route = data.route;
    var recorded = 0.0, gap = 0.0, longest = 0.0;
    for (var i = 0; i < route.offsets.length - 1; i++) {
      final length = route.offsets[i + 1] - route.offsets[i];
      final edge = i < data.segments.length ? data.segments[i] : null;
      final observation = edge?.index == i ? edge!.read(key) : missing;
      final value = observation.value;
      final valid = route.trip.mode == TravelMode.motorcycle
          ? value is String &&
                !const {
                  '',
                  'unknown',
                  'none',
                  'no',
                  'n/a',
                  'null',
                  '0',
                }.contains(value.trim().toLowerCase())
          : value is int && value > 0;
      if (observation.state == Evidence.mapped && valid) {
        recorded += length;
        gap = 0;
      } else {
        gap += length;
        if (gap > longest) longest = gap;
      }
    }
    return AttributeCoverage(recorded, route.offsets.last, longest);
  }
}

typedef RoadCoverage = ({AttributeCoverage surface, AttributeCoverage type});

RoadCoverage roadCoverage(RouteEnvironment data) => (
  surface: AttributeCoverage.measure(data, 'surface'),
  type: AttributeCoverage.measure(
    data,
    data.route.trip.mode == TravelMode.motorcycle ? 'road_class' : 'waytype',
  ),
);

/// Compare only the same two provider fields across all alternatives. No
/// Places requests, candidate OSM matches or selected-route-only enrichment.
Future<List<RoadCoverage?>> compareRoutes(
  RouteChoices options,
  bool Function() obsolete,
) async {
  final rows = <RoadCoverage?>[];
  for (final route in options.routes) {
    if (obsolete()) return const [];
    final data = await analyzeRoute(route, null, obsolete);
    if (obsolete()) return const [];
    rows.add(data == null ? null : roadCoverage(data));
  }
  return rows;
}
