import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data' show BytesBuilder;
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'environment.dart' show RouteEnvironment;
import 'road_evidence.dart';

const _maxAge = Duration(days: 90);
const _prefix = 'assets/osm/';
typedef _Edge = ({int i, LatLng a, LatLng b, bool? bridge, bool? tunnel});
typedef _Job = ({
  Map<String, dynamic> meta,
  Uint8List bytes,
  List<_Edge> edges,
});

class _Region {
  _Region(this.meta)
    : id = meta['id'] as String,
      bounds = (meta['bounds'] as List).cast<num>(),
      snapshot = DateTime.parse(meta['snapshot'] as String).toUtc() {
    if (meta['version'] != 1 ||
        !RegExp(r'^[A-Za-z0-9_-]{1,48}$').hasMatch(id) ||
        bounds.length != 4 ||
        bounds[2] <= bounds[0] ||
        bounds[3] <= bounds[1] ||
        bounds[2] - bounds[0] > .01 ||
        bounds[3] - bounds[1] > .01) {
      throw const FormatException();
    }
  }
  final Map<String, dynamic> meta;
  final String id;
  final List<num> bounds;
  final DateTime snapshot;
  // Keep the matching tolerance inside the extract, even at seams.
  bool contains(LatLng p) =>
      p.longitude >= bounds[0] + .0001 &&
      p.longitude <= bounds[2] - .0001 &&
      p.latitude >= bounds[1] + .0001 &&
      p.latitude <= bounds[3] - .0001;
}

Future<RoadExtract> _decode(_Region region, Uint8List bytes) async {
  if (bytes.length > 131072) throw const FormatException();
  final output = BytesBuilder(copy: false);
  await for (final chunk in gzip.decoder.bind(Stream.value(bytes))) {
    if (output.length + chunk.length > 524288) throw const FormatException();
    output.add(chunk);
  }
  final data =
      jsonDecode(utf8.decode(output.takeBytes())) as Map<String, dynamic>;
  for (final field in ['version', 'snapshot', 'bounds', 'id']) {
    if (jsonEncode(data[field]) != jsonEncode(region.meta[field])) {
      throw const FormatException();
    }
  }
  final records = data['records'] as List;
  if (records.isEmpty || records.length >= 500) throw const FormatException();
  final elements = <Map<String, dynamic>>[];
  final seen = <(bool, int)>{};
  for (final row in records) {
    final id = row[0] as int;
    final tags = row[1] as Map<String, dynamic>;
    final coords = row[2] as List;
    final node = coords.length == 2;
    if (id < 1 ||
        coords.length < 2 ||
        coords.length.isOdd ||
        !seen.add((node, id)) ||
        tags['highway'] is! String ||
        tags.values.any((v) => v is! String || v.length > 256) ||
        (node && !['crossing', 'street_lamp'].contains(tags['highway']))) {
      throw const FormatException();
    }
    Map<String, double> point(int j) => {
      'lat': (coords[j] as int) / 1e7,
      'lon': (coords[j + 1] as int) / 1e7,
    };
    elements.add({
      'type': node ? 'node' : 'way',
      'id': id,
      'tags': tags,
      if (node)
        ...point(0)
      else
        'geometry': [for (var i = 0; i < coords.length; i += 2) point(i)],
    });
  }
  return RoadExtract({'elements': elements});
}

Map<int, String> _nearby(RoadExtract extract, _Edge edge) {
  final scale = 111195 * math.cos(edge.a.latitude * math.pi / 180);
  double x(LatLng p) => (p.longitude - edge.a.longitude) * scale;
  double y(LatLng p) => (p.latitude - edge.a.latitude) * 111195;
  final dx = x(edge.b), dy = y(edge.b), len2 = dx * dx + dy * dy;
  final result = <int, String>{};
  if (len2 == 0) return result;
  for (final n in extract.nodes) {
    final a = x(n.point), b = y(n.point);
    final t = ((a * dx + b * dy) / len2).clamp(0, 1);
    final u = a - dx * t, v = b - dy * t;
    if (u * u + v * v <= 18 * 18) result[n.id] = n.type;
  }
  return result;
}

// Decode and compare only the selected edges, away from the map's UI isolate.
Future<Map<int, RoadEvidence>> _match(_Job job) async {
  final region = _Region(job.meta);
  final roads = await _decode(region, job.bytes);
  final results = <int, RoadEvidence>{};
  var comparisons = 0;
  for (final e in job.edges) {
    comparisons += roads.parts.length + roads.nodes.length;
    if (comparisons > 500000) break;
    final m = roads.match(e.a, e.b, bridge: e.bridge, tunnel: e.tunnel);
    results[e.i] = RoadEvidence(
      m.association,
      id: m.id,
      tags: m.tags,
      package: region.id,
      snapshot: region.snapshot,
      nearby: _nearby(roads, e),
    );
  }
  return results;
}

class OsmRegions {
  OsmRegions({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;
  final AssetBundle _bundle;
  final _cache = <String, Future<Uint8List>>{};
  Future<List<_Region>>? _index;

  Future<List<_Region>> _readIndex() async {
    final data =
        jsonDecode(await _bundle.loadString('${_prefix}index.json')) as Map;
    if (data.length > 256) throw const FormatException();
    return [
      for (final entry in data.entries)
        if (entry.key == entry.value['id'])
          _Region(entry.value as Map<String, dynamic>),
    ];
  }

  Future<Uint8List> _load(String id) async {
    final bytes = await _bundle.load('$_prefix$id.json.gz');
    if (bytes.lengthInBytes > 131072) throw const FormatException();
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  }

  Future<void> enrich(RouteEnvironment env, bool Function() obsolete) async {
    if (obsolete()) return;
    final points = env.route.points;
    final jobs = <_Region, List<_Edge>>{};
    try {
      final regions = await (_index ??= _readIndex());
      if (obsolete()) return;
      for (final s in env.segments) {
        final i = s.index;
        if (i % 256 == 255) {
          await Future<void>.delayed(Duration.zero);
          if (obsolete()) return;
        }
        final a = points[i], b = points[i + 1];
        for (final r in regions) {
          if (!r.contains(a) || !r.contains(b)) continue;
          if (!jobs.containsKey(r) && jobs.length >= 4) continue;
          final edges = jobs.putIfAbsent(r, () => []);
          if (edges.length >= 512) continue;
          edges.add((
            i: i,
            a: a,
            b: b,
            bridge: s.read('bridge').value as bool?,
            tunnel: s.read('tunnel').value as bool?,
          ));
          break;
        }
      }
    } catch (_) {
      _index = null;
      for (final s in env.segments) {
        s.local = const RoadEvidence(
          Association.unknown,
          state: Evidence.failed,
        );
      }
      return;
    }
    for (final job in jobs.entries) {
      if (obsolete()) return;
      final r = job.key;
      void mark(Evidence state) {
        for (final edge in job.value) {
          env.segments[edge.i].local = RoadEvidence(
            Association.unknown,
            state: state,
            package: r.id,
            snapshot: r.snapshot,
          );
        }
      }

      final age = env.time.difference(r.snapshot);
      if (age.isNegative || age >= _maxAge) {
        mark(Evidence.stale);
        continue;
      }
      try {
        final pending = _cache.putIfAbsent(r.id, () => _load(r.id));
        if (_cache.length > 4) _cache.remove(_cache.keys.first);
        final bytes = await pending;
        if (obsolete()) return;
        final results = await compute(_match, (
          meta: r.meta,
          bytes: bytes,
          edges: job.value,
        ));
        if (obsolete()) return;
        for (final e in results.entries) {
          env.segments[e.key].local = e.value;
        }
      } catch (_) {
        _cache.remove(r.id);
        mark(Evidence.failed);
      }
    }
  }
}
