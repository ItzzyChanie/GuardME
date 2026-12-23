import 'package:latlong2/latlong.dart';

enum TravelMode {
  walking('Walking', 'foot-walking'),
  driving('Driving', 'driving-car'),
  motorcycle('Motorcycle', 'motorcycle');

  const TravelMode(this.label, this.profile);
  final String label, profile;
}

typedef Trip = ({LatLng from, LatLng to, TravelMode mode});
typedef Maneuver = ({int index, String text, Map<String, dynamic> details});

const meters = Distance(roundResult: false);
bool usablePoint(LatLng p) =>
    p.latitude.abs() <= 85 && p.longitude.abs() <= 180;

class RouteFailure implements Exception {
  const RouteFailure(this.message);
  final String message;
}

class RoadRoute {
  RoadRoute(
    this.id,
    this.provider,
    this.trip,
    this.points,
    this.distance,
    this.seconds,
    this.steps, {
    this.roads = const [],
    this.extras = const {},
    this.dataset,
  }) {
    if (points.length < 2 ||
        !points.every(usablePoint) ||
        !distance.isFinite ||
        !seconds.isFinite ||
        distance <= 0 ||
        seconds <= 0) {
      throw const RouteFailure('Invalid route data.');
    }
    for (var i = 1; i < points.length; i++) {
      offsets.add(offsets.last + meters(points[i - 1], points[i]));
    }
    if (offsets.last < 1 ||
        steps.any((s) => s.index < 0 || s.index >= points.length)) {
      throw const RouteFailure('Invalid route geometry.');
    }
    if (meters(points.first, trip.from) > 100 ||
        meters(points.last, trip.to) > 100) {
      throw const RouteFailure(
        'No nearby road access. Choose a closer entrance.',
      );
    }
  }
  final String id, provider;
  final Trip trip;
  final List<LatLng> points;
  final double distance, seconds;
  final List<Maneuver> steps;
  final List<Map<String, dynamic>> roads;
  final Map<String, dynamic> extras;
  final String? dataset;
  final acquired = DateTime.now().toUtc();
  final offsets = <double>[0];
}

class RouteChoices {
  RouteChoices(this.routes) {
    if (routes.isEmpty) throw const RouteFailure('No accessible route found.');
    selected = fastest;
  }
  final List<RoadRoute> routes;
  late int selected;
  late final fastest = routes.indexOf(
    routes.reduce((a, b) => a.seconds <= b.seconds ? a : b),
  );
  RoadRoute get current => routes[selected];
}

abstract interface class RoutingProvider {
  Future<RouteChoices> routes(Trip trip, Future<void> abort);
}
