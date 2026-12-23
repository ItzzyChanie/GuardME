import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'map_client.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'route_model.dart';

const navigationMetrics = bool.fromEnvironment('GUARDME_NAV_METRICS');
// Restricted to timing, counts and mode. No provider text, URIs or coordinates.
void navMetric(String sample) {
  if (navigationMetrics) {
    const MethodChannel(
      'guardme/navigation',
    ).invokeMethod<void>('timing', sample).catchError((_) {});
  }
}

const orsKey = String.fromEnvironment('OPENROUTESERVICE_API_KEY');

class DirectionsBudget {
  DirectionsBudget({this.daily = 1800});
  final int daily;
  final starts = <DateTime>[];
  DateTime? until;
  String blocked = '';
  void reserve(DateTime now) {
    if (until?.isAfter(now) ?? false) throw RouteFailure(blocked);
    starts.removeWhere((t) => now.difference(t) >= const Duration(days: 1));
    if (starts.length >= daily) {
      throw const RouteFailure('Daily routing limit reached. Try after reset.');
    }
    if (starts.length >= 35 &&
        now.difference(starts[starts.length - 35]).inSeconds < 60) {
      throw const RouteFailure('Routing rate limit. Wait a minute.');
    }
    starts.add(now);
  }
}

class RouteRequests {
  RouteRequests(this.provider, {DateTime Function()? now})
    : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  final _cache =
      <TravelMode, ({DateTime at, RouteChoices result, bool pinned})>{};
  void clear() {
    cancel();
    _cache.clear();
  }

  RouteChoices? recent(Trip t, {bool pinned = false}) {
    final hit = _cache[t.mode];
    if (hit == null || pinned != hit.pinned) return null;
    final age = _now().difference(hit.at);
    final old = hit.result.current.trip;
    if (age.isNegative ||
        age >= const Duration(minutes: 2) ||
        old.to != t.to ||
        (pinned ? old.from != t.from : meters(old.from, t.from) > 10)) {
      return null;
    }
    return hit.result;
  }

  final RoutingProvider provider;
  Trip? _trip;
  Completer<void>? _stop;
  Future<RouteChoices>? _pending;
  void cancel() {
    _stop?.complete();
    _stop = null;
    _trip = null;
    _pending = null;
  }

  Future<RouteChoices> load(
    Trip trip, {
    bool pinned = false,
    bool refresh = false,
  }) {
    if (trip == _trip) return _pending!;
    cancel();
    final hit = refresh ? null : recent(trip, pinned: pinned);
    if (hit != null) return Future.value(hit);
    _trip = trip;
    final stop = _stop = Completer<void>();
    return _pending = provider
        .routes(trip, stop.future)
        .then((result) {
          if (_stop == stop && !refresh) {
            _cache[trip.mode] = (at: _now(), result: result, pinned: pinned);
          }
          return result;
        })
        .whenComplete(() {
          if (_stop == stop) cancel();
        });
  }
}

class Directions implements RoutingProvider {
  Directions(
    this.maps, {
    this.ors = orsKey,
    http.Client? client,
    DirectionsBudget? budget,
    this.deadline = const Duration(seconds: 10),
    this.backoff = const Duration(milliseconds: 650),
    this.onRetry,
  }) : client = client ?? http.Client(),
       budget = budget ?? _shared;
  static final _shared = DirectionsBudget();
  final MapClient maps;
  final Duration deadline, backoff;
  final void Function()? onRetry;
  final String ors;
  final http.Client client;
  final DirectionsBudget budget;
  void close() => client.close();

  @override
  Future<RouteChoices> routes(Trip trip, Future<void> abort) async {
    final bike = trip.mode == TravelMode.motorcycle;
    if (!usablePoint(trip.from) || !usablePoint(trip.to)) {
      throw const RouteFailure('Invalid start or destination.');
    }
    final gap = meters(trip.from, trip.to);
    if (gap < 10) {
      throw const RouteFailure(
        'Already near the destination. Choose another point.',
      );
    }
    if ((bike ? maps.key : ors).trim().isEmpty) {
      throw const RouteFailure('Routing key missing. Check local setup.');
    }
    var obsolete = false;
    abort.then((_) {
      obsolete = true;
    });
    for (var attempt = 0; ; attempt++) {
      if (maps.offline.value) {
        throw const RouteFailure('Connect for directions.');
      }
      final stop = Completer<void>();
      void cancel() {
        if (!stop.isCompleted) stop.complete();
      }

      abort.then((_) => cancel());
      final clock = Stopwatch()..start();
      try {
        if (bike) {
          await maps.budget.reserveMotorcycle(() => stop.isCompleted);
        } else {
          budget.reserve(DateTime.now());
        }
        if (obsolete) throw const RouteFailure('Request cancelled.');
        final request = bike
            ? _motorcycle(trip)
            : _ors(trip, attempt == 0 && gap <= 100000, attempt == 0);
        final req =
            http.AbortableRequest(
                request.method,
                request.url,
                abortTrigger: stop.future,
              )
              ..followRedirects = false
              ..headers.addAll(request.headers)
              ..bodyBytes = request.bodyBytes;
        final queued = clock.elapsedMilliseconds;
        final response = await client
            .send(req)
            .then(http.Response.fromStream)
            .timeout(deadline);
        final received = clock.elapsedMilliseconds;
        if (obsolete) throw const RouteFailure('Request cancelled.');
        final status = response.statusCode;
        if (status != 200) {
          if (!bike &&
              attempt == 0 &&
              status == 400 &&
              response.body.contains('extra_info')) {
            // Retry once without optional data if the hosted schema changes.
            continue;
          }
          if ([408, 502, 503, 504].contains(status) &&
              attempt == 0 &&
              response.headers['retry-after'] == null) {
            throw TimeoutException('Temporary provider failure');
          }
          _failure(response, bike);
        }
        final parseClock = Stopwatch()..start();
        final choices = parseRoutes(
          jsonDecode(utf8.decode(response.bodyBytes)),
          trip,
        );
        if (navigationMetrics) {
          navMetric(
            'directions ${trip.mode.name} attempt=$attempt queue=$queued http=${received - queued} parseUs=${parseClock.elapsedMicroseconds}',
          );
        }
        if (bike && choices.current.distance >= 500000) {
          maps.budget.charge(
            false,
            DateTime.now().toUtc(),
            credits: choices.current.distance ~/ 500000,
          );
        }
        return choices;
      } on RouteFailure {
        rethrow;
      } on MapFailure catch (e) {
        throw RouteFailure(e.message);
      } on HandshakeException {
        throw const RouteFailure('Secure connection failed.');
      } catch (e) {
        if (obsolete || e is http.RequestAbortedException) {
          throw const RouteFailure('Request cancelled.');
        }
        if (e is! TimeoutException &&
            e is! SocketException &&
            e is! http.ClientException) {
          throw const RouteFailure('Incomplete route data. Try another route.');
        }
        if (navigationMetrics) {
          navMetric(
            'transient ${trip.mode.name} attempt=$attempt elapsed=${clock.elapsedMilliseconds}',
          );
        }
        if (attempt != 0) {
          if (e is TimeoutException) {
            throw const RouteFailure('Directions timed out. Retry when ready.');
          }
          throw const RouteFailure(
            'Routing connection interrupted. Check your connection.',
          );
        }
      } finally {
        cancel();
      }
      onRetry?.call();
      await Future.any([abort, Future<void>.delayed(backoff)]);
      if (obsolete) throw const RouteFailure('Request cancelled.');
    }
  }

  http.Request _motorcycle(Trip t) => http.Request(
    'GET',
    Uri.https('api.geoapify.com', '/v1/routing', {
      'mode': t.mode.profile,
      'waypoints':
          '${t.from.latitude},${t.from.longitude}|${t.to.latitude},${t.to.longitude}',
      'avoid': 'highways|tolls',
      'details': 'instruction_details|route_details',
      'apiKey': maps.key,
    }),
  );

  http.Request _ors(Trip t, bool alternatives, bool details) =>
      http.Request(
          'POST',
          Uri.https(
            'api.heigit.org',
            '/openrouteservice/v2/directions/${t.mode.profile}/geojson',
          ),
        )
        ..headers.addAll({
          'Authorization': ors,
          'Content-Type': 'application/json',
        })
        ..body = jsonEncode({
          'coordinates': [
            for (final p in [t.from, t.to]) [p.longitude, p.latitude],
          ],
          if (alternatives) 'alternative_routes': {'target_count': 3},
          if (details)
            'extra_info': [
              'surface',
              'waytype',
              'waycategory',
              if (t.mode == TravelMode.driving) 'roadaccessrestrictions',
            ],
        });

  Never _failure(http.Response response, bool bike) {
    final code = response.statusCode;
    final detail = utf8
        .decode(response.bodyBytes.take(2048).toList(), allowMalformed: true)
        .toLowerCase();
    final exhausted =
        code == 402 ||
        detail.contains('quota exceeded') ||
        detail.contains('daily limit') ||
        detail.contains('insufficient credits') ||
        detail.contains('out of credits') ||
        response.headers['x-ratelimit-remaining'] == '0';
    final message = exhausted
        ? 'Routing quota exhausted. Try after reset.'
        : switch (code) {
            401 || 403 => 'Routing key rejected or access denied.',
            429 => 'Routing rate limit reached. Wait before retrying.',
            408 || 504 => 'Directions timed out. Retry later.',
            400 || 404 || 422 =>
              detail.contains('profile') || detail.contains('unsupported mode')
                  ? 'Travel mode unavailable.'
                  : 'No route found. Check road access and distance.',
            _ => 'Routing service unavailable. Try later.',
          };
    if (exhausted || code == 429 || code == 401 || code == 403) {
      final retry = response.headers['retry-after'];
      final reset = int.tryParse(response.headers['x-ratelimit-reset'] ?? '');
      final now = DateTime.now();
      var seconds = int.tryParse(retry ?? '');
      if (seconds == null && retry != null) {
        try {
          seconds = HttpDate.parse(retry).difference(now).inSeconds + 1;
        } catch (_) {}
      }
      if (exhausted && reset != null) {
        seconds = reset - now.millisecondsSinceEpoch ~/ 1000 + 1;
      }
      final pause = Duration(
        seconds: seconds != null && seconds > 0
            ? seconds
            : exhausted
            ? 900
            : 60,
      );
      if (bike) {
        maps.budget.pause(pause, MapFailure(message));
      } else {
        budget.until = now.add(pause);
        budget.blocked = message;
      }
    }
    throw RouteFailure(message);
  }
}

final _restricted = RegExp(
  r'\b(expressway|tollway|skyway|nlex|slex|sctex|tplex|calax|naiax|cavitex|cclex|mcx|ctbex|star toll|e[1-5])\b',
  caseSensitive: false,
);

RouteChoices parseRoutes(Map<String, dynamic> data, Trip t) {
  final bike = t.mode == TravelMode.motorcycle;
  final routes = <RoadRoute>[];
  RouteFailure? rejected;
  for (final f in data['features'] as List) {
    try {
      final a = f['properties'], g = f['geometry'];
      if (bike && a['mode'] != 'motorcycle') {
        throw const RouteFailure('Motorcycle routing unavailable.');
      }
      if (g['type'] != (bike ? 'MultiLineString' : 'LineString')) {
        throw const FormatException();
      }
      final coords = bike
          ? (g['coordinates'] as List).single
          : g['coordinates'];
      final points = <LatLng>[
        for (final c in coords)
          LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
      ];
      final summary = bike ? a : a['summary'];
      final segment = (a[bike ? 'legs' : 'segments'] as List).single;
      final steps = <Maneuver>[];
      final roads = <Map<String, dynamic>>[];
      for (final s in segment['steps'] as List) {
        roads.add(s);
        final text = bike ? (s['instruction']?['text']) : s['instruction'];
        if (bike &&
            (s['toll'] == true ||
                '${s["road_class"]}'.startsWith('motorway') ||
                _restricted.hasMatch('${s["name"]} $text'))) {
          throw const RouteFailure(
            'Possible expressway or toll road. Motorcycle guidance withheld.',
          );
        }
        if (text is String && text.trim().isNotEmpty) {
          final index = bike ? s['from_index'] : s['way_points'][0];
          steps.add((
            index: index as int,
            text: text,
            details: s as Map<String, dynamic>,
          ));
        }
      }
      if (bike && !roads.any((s) => s['road_class'] != null)) {
        throw const RouteFailure('Motorcycle road details unavailable.');
      }
      final provider = bike ? 'Geoapify' : 'openrouteservice';
      routes.add(
        RoadRoute(
          '$provider-${t.mode.name}-${routes.length}',
          provider,
          t,
          points,
          (summary['distance'] as num).toDouble(),
          (summary[bike ? 'time' : 'duration'] as num).toDouble(),
          steps,
          roads: roads,
          extras: a['extras'] is Map<String, dynamic> ? a['extras'] : const {},
          dataset: switch (data['metadata']) {
            {'engine': {'osm_date': String date}} => date,
            _ => null,
          },
        ),
      );
    } on RouteFailure catch (e) {
      rejected = e;
    } catch (_) {
      rejected = const RouteFailure('Invalid route response.');
    }
  }
  if (routes.isEmpty && rejected != null) throw rejected;
  return RouteChoices(routes);
}
