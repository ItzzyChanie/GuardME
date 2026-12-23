import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'map_client.dart';
import 'route_model.dart';

enum PlaceGroup {
  assistance(
    'Assistance',
    'service.police,service.fire_station,healthcare.hospital,healthcare.clinic_or_praxis,office.government,emergency.ambulance_station,emergency.marine_rescue,emergency.water_rescue,emergency.mountain_rescue',
  ),
  public(
    'Public places',
    'healthcare.pharmacy,commercial.convenience,commercial.shopping_mall,commercial.supermarket,education.school,education.university,education.college',
  );

  const PlaceGroup(this.label, this.categories);
  final String label, categories;
}

enum Kind {
  police('Police'),
  fire('Fire station'),
  hospital('Hospital'),
  clinic('Clinic / practice'),
  hall('Barangay hall'),
  rescue('Emergency service base'),
  pharmacy('Pharmacy'),
  store('Convenience store'),
  mall('Shopping mall'),
  market('Supermarket'),
  school('School / university');

  const Kind(this.label);
  final String label;
}

class Facility {
  const Facility(
    this.id,
    this.point,
    this.kind,
    this.name,
    this.address,
    this.phone,
    this.hours,
  );
  final String id;
  final LatLng point;
  final Kind kind;
  final String? name, address, phone, hours;
  String get label => name ?? kind.label;
}

class PlaceSample {
  const PlaceSample(
    this.center,
    this.radius,
    this.group,
    this.acquired,
    this.items,
    this.bytes,
    this.incomplete,
  );
  final LatLng center;
  final int radius, bytes;
  final PlaceGroup group;
  final DateTime acquired;
  final List<Facility> items;
  final bool incomplete;
  static const source = 'Geoapify Places v2 · © OpenStreetMap contributors';
  bool stale(DateTime now) =>
      now.isBefore(acquired) ||
      now.difference(acquired) >= const Duration(minutes: 15);
}

String? _field(dynamic v) =>
    v is String && v.trim().isNotEmpty && v.length <= 300 ? v.trim() : null;

Kind? _kind(PlaceGroup group, List categories, String? name) {
  for (final key in group.categories.split(',')) {
    if (!categories.any(
      (s) => s == key || (s is String && s.startsWith('$key.')),
    )) {
      continue;
    }
    switch (key) {
      case 'service.police':
        return Kind.police;
      case 'service.fire_station':
        return Kind.fire;
      case 'healthcare.hospital':
        return Kind.hospital;
      case 'healthcare.clinic_or_praxis':
        return Kind.clinic;
      case 'office.government':
        if (RegExp(
          r'\b(barangay|brgy\.?)\s+.*hall\b|\bhall of barangay\b',
          caseSensitive: false,
        ).hasMatch(name ?? '')) {
          return Kind.hall;
        }
        continue;
      case 'healthcare.pharmacy':
        return Kind.pharmacy;
      case 'commercial.convenience':
        return Kind.store;
      case 'commercial.shopping_mall':
        return Kind.mall;
      case 'commercial.supermarket':
        return Kind.market;
      default:
        return key.startsWith('emergency.') ? Kind.rescue : Kind.school;
    }
  }
  return null;
}

PlaceSample parsePlaces(
  List<int> bytes,
  LatLng center,
  int radius,
  PlaceGroup group,
  DateTime at,
) {
  final data = jsonDecode(utf8.decode(bytes));
  if (data is! Map || data['features'] is! List) throw const FormatException();
  final rows = data['features'] as List;
  final found = <String, Facility>{};
  var incomplete = rows.length >= 20;
  for (final row in rows.take(20)) {
    try {
      final p = row['properties'] as Map;
      final c = row['geometry']['coordinates'] as List;
      final point = LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble());
      if (!usablePoint(point) || meters(center, point) > radius + 1) {
        throw const FormatException();
      }
      final name = _field(p['name']);
      final kind = _kind(group, p['categories'] as List, name);
      if (kind == null) {
        incomplete = true;
        continue;
      }
      final id = _field(p['place_id']) ?? '$kind:$name:$point';
      final raw = p['datasource']?['raw'];
      final contact = p['contact'];
      if (found.values.any(
        (f) =>
            f.kind == kind &&
            f.name == name &&
            meters(f.point, point) < (name == null ? 1 : 12),
      )) {
        continue;
      }
      found[id] = Facility(
        id,
        point,
        kind,
        name,
        _field(p['formatted']) ?? _field(p['address_line2']),
        _field(p['phone']) ??
            _field(contact is Map ? contact['phone'] : null) ??
            _field(raw is Map ? raw['phone'] : null),
        _field(p['opening_hours']) ??
            _field(raw is Map ? raw['opening_hours'] : null),
      );
    } catch (_) {
      incomplete = true;
    }
  }
  final items = found.values.toList()
    ..sort(
      (a, b) => meters(center, a.point).compareTo(meters(center, b.point)),
    );
  return PlaceSample(
    center,
    radius,
    group,
    at,
    List.unmodifiable(items),
    bytes.length,
    incomplete,
  );
}

// Map-session only. Retain normalized records, never response bodies or route history.
class Places {
  Places(this.client, {this.limit = 16, DateTime Function()? clock})
    : now = clock ?? DateTime.now;
  final MapClient client;
  final int limit;
  final DateTime Function() now;
  final cache = <PlaceSample>[];
  final _pending =
      <({LatLng center, int radius, PlaceGroup group}), Future<PlaceSample>>{};
  final _stop = Completer<void>();
  void close() {
    if (!_stop.isCompleted) _stop.complete();
    cache.clear();
  }

  PlaceSample? cached(LatLng point, PlaceGroup group, int radius) {
    final at = now();
    cache.removeWhere((s) => s.stale(at));
    for (final s in cache.reversed) {
      if (s.group == group &&
          s.radius == radius &&
          meters(s.center, point) < 100) {
        return s;
      }
    }
    return null;
  }

  Future<PlaceSample> find(
    LatLng point,
    PlaceGroup group, {
    int radius = 1000,
    bool refresh = false,
  }) async {
    if (!usablePoint(point) ||
        ![1000, 3000].contains(radius) ||
        _stop.isCompleted) {
      throw const MapFailure('Invalid nearby search.');
    }
    bool matches(LatLng p, PlaceGroup g, int r) =>
        g == group && radius == r && meters(p, point) < 100;
    final hit = cached(point, group, radius);
    if (client.offline.value) {
      if (hit != null) return hit;
      throw const MapFailure(
        'Offline · No recent results for this area and group.',
      );
    }
    if (hit != null &&
        (!refresh || now().difference(hit.acquired).inSeconds < 5)) {
      return hit;
    }
    for (final e in _pending.entries) {
      if (matches(e.key.center, e.key.group, e.key.radius)) return e.value;
    }
    final key = (center: point, radius: radius, group: group);
    final task = _load(point, group, radius);
    _pending[key] = task;
    try {
      final s = await task;
      if (!_stop.isCompleted && limit > 0) {
        cache.removeWhere((s) => matches(s.center, s.group, s.radius));
        cache.add(s);
        while (cache.length > limit) {
          cache.removeAt(0);
        }
      }
      return s;
    } finally {
      _pending.remove(key);
    }
  }

  Future<PlaceSample> _load(LatLng p, PlaceGroup group, int radius) async {
    final xy =
        '${p.longitude.toStringAsFixed(5)},${p.latitude.toStringAsFixed(5)}';
    final uri = Uri.https('api.geoapify.com', '/v2/places', {
      'categories': group.categories,
      'filter': 'circle:$xy,$radius',
      'bias': 'proximity:$xy',
      'limit': '20',
    });
    try {
      final response = await client.send(
        http.AbortableRequest('GET', uri, abortTrigger: _stop.future),
      );
      return parsePlaces(
        await response.stream.toBytes(),
        p,
        radius,
        group,
        now().toUtc(),
      );
    } on MapFailure {
      rethrow;
    } catch (_) {
      throw const MapFailure(
        'Facility information unavailable. Check your connection.',
      );
    }
  }
}
