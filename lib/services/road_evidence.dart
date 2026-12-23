import 'dart:math' as math;
import 'package:latlong2/latlong.dart';
import 'route_model.dart';

enum Evidence { mapped, negative, missing, stale, ambiguous, failed, outside }

enum Association { providerIndex, geographicCandidate, ambiguous, unknown }

typedef Observation = ({Evidence state, Object? value});
const missing = (state: Evidence.missing, value: null);

// Adapter for small, bounded OSM extracts.
// Never infer a level from GPS elevation or treat a nearby lamp as lit=yes.
class RoadEvidence {
  const RoadEvidence(
    this.association, {
    this.id,
    this.tags = const {},
    this.state,
    this.package,
    this.snapshot,
    this.nearby = const {},
  });
  // Nearby infrastructure is context only, never a road attribute.
  final Map<int, String> nearby;
  final Evidence? state;
  final String? package;
  final DateTime? snapshot;
  final Association association;
  final int? id;
  final Map<String, dynamic> tags;
  Observation read(String key) {
    if (state != null) return (state: state!, value: null);
    if (association == Association.ambiguous) {
      return (state: Evidence.ambiguous, value: null);
    }
    final v = tags[key];
    if (v is! String || v.isEmpty || v == 'unknown') return missing;
    return (state: v == 'no' ? Evidence.negative : Evidence.mapped, value: v);
  }
}

class RoadExtract {
  RoadExtract(Map<String, dynamic> data) {
    if (data['remark'] != null ||
        data['elements'] is! List ||
        (data['elements'] as List).length >= 500) {
      throw const FormatException();
    }
    for (final e in data['elements']) {
      final tags = e['tags'];
      if (tags is! Map<String, dynamic> || tags['highway'] == null) continue;
      if (e['type'] == 'node') {
        final k = tags['highway'];
        if (k == 'crossing' || k == 'street_lamp') {
          nodes.add((id: e['id'] as int, type: k as String, point: point(e)));
        }
        continue;
      }
      if (e['type'] != 'way') continue;
      final line = (e['geometry'] as List).map(point).toList();
      for (var i = 1; i < line.length; i++) {
        if (parts.length >= 10000) throw const FormatException();
        parts.add((a: line[i - 1], b: line[i], tags: tags, id: e['id'] as int));
      }
    }
  }
  static LatLng point(dynamic p) {
    final x = LatLng(
      (p['lat'] as num).toDouble(),
      (p['lon'] as num).toDouble(),
    );
    if (!usablePoint(x)) throw const FormatException();
    return x;
  }

  final nodes = <({int id, String type, LatLng point})>[];
  final parts = <({LatLng a, LatLng b, Map<String, dynamic> tags, int id})>[];

  RoadEvidence match(LatLng a, LatLng b, {bool? bridge, bool? tunnel}) {
    final scale = 111195 * math.cos(a.latitude * math.pi / 180);
    double x(LatLng p) => (p.longitude - a.longitude) * scale;
    double y(LatLng p) => (p.latitude - a.latitude) * 111195;
    final dx = x(b), dy = y(b), length = math.sqrt(dx * dx + dy * dy);
    if (length < 2) return const RoadEvidence(Association.unknown);
    final candidates = <int, Map<String, dynamic>>{};
    for (final p in parts) {
      final ax = x(p.a), ay = y(p.a), vx = x(p.b) - ax, vy = y(p.b) - ay;
      final size = vx * vx + vy * vy;
      if (size < 1 ||
          (vx * dx + vy * dy).abs() < .94 * math.sqrt(size) * length) {
        continue;
      }
      // Require both endpoints and alignment, retaining all parallel candidates.
      bool close(double u, double v) {
        final t = ((u * vx + v * vy) / size).clamp(0, 1);
        final ex = u - t * vx, ey = v - t * vy;
        return ex * ex + ey * ey <= 64;
      }

      if (close(-ax, -ay) && close(dx - ax, dy - ay)) candidates[p.id] = p.tags;
    }
    if (candidates.isEmpty) return const RoadEvidence(Association.unknown);
    const uncertain = RoadEvidence(Association.ambiguous);
    if (candidates.length != 1) return uncertain;
    final tags = candidates.values.single;
    final layer = tags['layer'];
    if (layer != null && layer != '0') return uncertain;
    for (final entry in {'bridge': bridge, 'tunnel': tunnel}.entries) {
      final v = tags[entry.key];
      if (entry.value == true || v != null && v != 'no') return uncertain;
    }
    return RoadEvidence(
      Association.geographicCandidate,
      id: candidates.keys.single,
      tags: tags,
    );
  }
}
