import 'dart:math' as math;
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'route_model.dart';
import 'safety_location.dart';

LatLng locationOf(Position p) => LatLng(p.latitude, p.longitude);
bool freshFix(Position? p, DateTime now, TravelMode mode) =>
    p != null &&
    validPosition(p, mode == TravelMode.walking ? 25 : 40) &&
    usablePoint(locationOf(p)) &&
    !p.timestamp.isAfter(now) &&
    now.difference(p.timestamp) <= const Duration(seconds: 20);

double turnDelta(double from, double to) => (to - from + 540) % 360 - 180;
double screenBearing(double heading, double rotation) =>
    (heading + rotation) % 360;

double? travelCourse(Position p) {
  if (!p.speed.isFinite ||
      p.speed < 1.2 ||
      p.speedAccuracy < 0 ||
      p.speedAccuracy >= p.speed ||
      p.headingAccuracy <= 0 ||
      p.headingAccuracy > 35 ||
      !p.headingAccuracy.isFinite ||
      !p.heading.isFinite ||
      p.heading < 0 ||
      p.heading >= 360) {
    return null;
  }
  return p.heading;
}

class HeadingFilter {
  double? value;
  // GPS course remains an input to road matching only. The phone can
  // point anywhere relative to the user's direction of travel.
  double? update(double? target) {
    if (target == null || !target.isFinite || target < 0 || target >= 360) {
      return value = null;
    }
    final previous = value;
    if (previous == null) return value = target;
    final delta = turnDelta(previous, target);
    if (delta.abs() < 1.5) return value;
    return value = (previous + delta * .34) % 360;
  }
}

class Navigation {
  Navigation(this.route);
  final RoadRoute route;
  TravelMode get mode => route.trip.mode;
  bool get walking => mode == TravelMode.walking;
  double get corridor => switch (mode) {
    TravelMode.walking => 25,
    TravelMode.motorcycle => 40,
    TravelMode.driving => 50,
  };
  double get arrivalRadius => walking ? 18 : 30;
  double along = 0;
  int _misses = 0, _near = 0, _segment = 0;
  Position? _firstMiss, _last;
  DateTime? lastRequest;
  bool arrived = false, failed = false, pending = false;
  bool _movedAway = false;
  bool get deviated => _misses >= 3 && _movedAway;
  void signalLost() {
    _near = 0;
    _misses = 0;
    _movedAway = false;
    _firstMiss = null;
  }

  // Road attributes are hints only. Never infer the user's road level.
  bool structureAt(int index) {
    if (mode != TravelMode.motorcycle) return false;
    for (final road in route.roads) {
      final a = road['from_index'], b = road['to_index'];
      if (a is int && b is int && index >= a && index < b) {
        return road['bridge'] == true || road['tunnel'] == true;
      }
    }
    return false;
  }

  double get remaining => route.distance * (1 - along / route.offsets.last);
  double get eta => route.seconds * remaining / route.distance;
  ({String text, double distance})? get next {
    for (final s in route.steps) {
      final delta = route.offsets[s.index] - along;
      if (delta >= -2 &&
          (s.index != route.points.length - 1 || delta <= arrivalRadius)) {
        if (s.index == route.points.length - 1 && !arrived) return null;
        return (text: s.text, distance: math.max(0.0, delta));
      }
    }
    return null;
  }

  bool reserve(DateTime now, {bool manual = false}) {
    if (pending || arrived || (!manual && failed)) return false;
    if (lastRequest != null &&
        now.difference(lastRequest!).inSeconds < (walking ? 60 : 45)) {
      return false;
    }
    lastRequest = now;
    pending = true;
    return true;
  }

  // Local tangent-plane projection. Restrict candidates to plausible forward
  // movement and bias ties toward continuity at crossings and switchbacks.
  bool observe(Position p, DateTime now) {
    final last = _last;
    if (arrived ||
        !freshFix(p, now, mode) ||
        last != null && !p.timestamp.isAfter(last.timestamp)) {
      return false;
    }
    final pos = locationOf(p);
    final dt = last == null
        ? 0.0
        : p.timestamp.difference(last.timestamp).inMilliseconds / 1000;
    if (dt > 12) signalLost();
    _last = p;
    final moved = last == null ? 0.0 : meters(locationOf(last), pos);
    final course = travelCourse(p);
    final speedBound = dt * (walking ? 4 : 48) + 15;
    final advance = last == null
        ? 100.0
        : math.min(
            speedBound,
            math.max(
              moved * 1.6 + 15,
              course == null ? 0.0 : math.min(250.0, p.speed * dt * 1.35 + 10),
            ),
          );
    final structure = structureAt(_segment);
    final scale = 111195 * math.cos(pos.latitude * math.pi / 180);
    double best = double.infinity, gap = double.infinity, offset = along;
    int segment = _segment;
    for (
      int i = _segment;
      i < route.points.length - 1 && route.offsets[i] <= along + advance;
      i++
    ) {
      final a = route.points[i], b = route.points[i + 1];
      final x = (a.longitude - pos.longitude) * scale,
          y = (a.latitude - pos.latitude) * 111195;
      final dx = (b.longitude - a.longitude) * scale,
          dy = (b.latitude - a.latitude) * 111195;
      final len = dx * dx + dy * dy;
      if (len == 0) continue;
      final t = (-(x * dx + y * dy) / len).clamp(0.0, 1.0);
      final candidate =
          route.offsets[i] + t * (route.offsets[i + 1] - route.offsets[i]);
      if (candidate > along + advance || candidate < along - 30) continue;
      final d = math.sqrt(math.pow(x + t * dx, 2) + math.pow(y + t * dy, 2));
      final delta = candidate - along;
      final bearing = math.atan2(dx, dy) * 180 / math.pi;
      final angle = course == null ? 0.0 : turnDelta(course, bearing).abs();
      if (angle > 120 && delta > 10 && i > _segment) continue;
      // Treat large advances onto a different structure as ambiguous in
      // poor GPS. Preserve the last match until a stronger fix arrives.
      if (delta > 30 && p.accuracy > 18 && structure != structureAt(i)) {
        continue;
      }
      final score = d + delta.abs() * .12 + angle * .16;
      if (score < best) {
        best = score;
        gap = d;
        offset = candidate;
        segment = i;
      }
    }
    final matched = gap <= math.max(walking ? 15 : 25, p.accuracy);
    if (gap > corridor + p.accuracy) {
      _near = 0;
      if (_misses++ == 0) _firstMiss = p;
      _movedAway =
          p.timestamp.difference(_firstMiss!.timestamp).inSeconds >= 5 &&
          meters(locationOf(_firstMiss!), pos) >
              math.max(p.accuracy, walking ? 10 : 20);
      return deviated;
    }
    _misses = 0;
    _movedAway = false;
    if (matched && offset > along) {
      along = offset;
      _segment = segment;
    }
    final near =
        route.offsets.last - along <= arrivalRadius &&
        p.accuracy <= arrivalRadius &&
        meters(pos, route.points.last) <= arrivalRadius;
    _near = near ? _near + 1 : 0;
    arrived = _near >= 2;
    return false;
  }
}
