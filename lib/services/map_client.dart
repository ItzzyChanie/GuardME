import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:latlong2/latlong.dart';
import 'map_diagnostics.dart';

const mapKey = String.fromEnvironment('GEOAPIFY_API_KEY');
const tileDimension = 512;
const tileTemplate =
    'https://maps.geoapify.com/v1/tile/osm-bright/{z}/{x}/{y}@2x.png';

typedef Destination = ({String label, LatLng point});

String _area(LatLng center) =>
    'proximity:${center.longitude.toStringAsFixed(2)},${center.latitude.toStringAsFixed(2)}';

String _normalized(String text) =>
    text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

// Only real provider matches, retained for this map screen's lifetime.
class SuggestionCache {
  SuggestionCache({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  final _entries =
      <
        ({String area, String query}),
        ({DateTime expires, List<Destination> places})
      >{};

  void remember(String query, LatLng center, List<Destination> places) {
    if (places.isEmpty) return;
    final key = (area: _area(center), query: _normalized(query));
    _entries.remove(key);
    if (_entries.length >= 24) _entries.remove(_entries.keys.first);
    _entries[key] = (
      expires: _now().add(const Duration(minutes: 5)),
      places: List.unmodifiable(places),
    );
  }

  ({bool exact, List<Destination> places}) lookup(String query, LatLng center) {
    final now = _now();
    _entries.removeWhere((_, entry) => !entry.expires.isAfter(now));
    final area = _area(center);
    final text = _normalized(query);
    final hit = _entries[(area: area, query: text)];
    if (hit != null) return (exact: true, places: hit.places);
    final matches = <Destination>{};
    if (text.length >= 3) {
      for (final key in _entries.keys.toList().reversed) {
        if (key.area != area) continue;
        for (final place in _entries[key]!.places) {
          if (_normalized(place.label).contains(text)) matches.add(place);
          if (matches.length == 5) break;
        }
        if (matches.length == 5) break;
      }
    }
    return (exact: false, places: matches.toList());
  }

  void clear() => _entries.clear();
}

class MapFailure implements Exception {
  const MapFailure(this.message);
  final String message;
}

class _ServerUnavailable implements Exception {}

MapFailure _transportFailure(Object error, bool tile) {
  if (error is TimeoutException) {
    return MapFailure(
      tile ? 'Map tiles timed out.' : 'Search timed out. Tap to retry.',
    );
  }
  if (error is _ServerUnavailable) {
    return const MapFailure('Map provider temporarily unavailable. Try later.');
  }
  if (error is SocketException) {
    return const MapFailure(
      'Cannot reach the map server. Check your connection.',
    );
  }
  if (error is HandshakeException) {
    return const MapFailure('Could not establish a secure map connection.');
  }
  if (error is FormatException) {
    return const MapFailure('Incomplete map data. Try again.');
  }
  return MapFailure(
    tile
        ? 'Some map tiles could not load.'
        : 'Search unavailable. Tap to retry.',
  );
}

// Shared across tab changes. This is a local guard, not account-wide metering.
class MapBudget {
  int _places = 0;
  DateTime? _placesUntil;
  MapFailure? _placesFailure;
  void reservePlace(DateTime now) {
    if (_placesUntil?.isAfter(now) ?? false) throw _placesFailure!;
    if (_day == DateTime.utc(now.year, now.month, now.day) && _places >= 80) {
      throw const MapFailure(
        'Daily nearby search limit reached. Try tomorrow.',
      );
    }
  }

  void pausePlaces(Duration duration, MapFailure reason) {
    _placesUntil = DateTime.now().add(duration);
    _placesFailure = reason;
  }

  DateTime? _day, _blockedUntil;
  int _units = 0;
  double get credits => _units / 4;
  // Independent starts: at most 10 tiles + 2 searches per second (4.5 credits).
  Future<void> _tiles = Future.value(), _searches = Future.value();
  final _starts = Queue<int>();
  final _clock = Stopwatch()..start();

  // Four visible tiles may start together. Both windows are rolling, so
  // rapid gestures cannot spend the whole allowance repeatedly.
  Future<void> _waitForTiles() async {
    while (true) {
      final now = _clock.elapsedMilliseconds;
      while (_starts.isNotEmpty && now - _starts.first >= 1000) {
        _starts.removeFirst();
      }
      final delay = _starts.length >= 10
          ? _starts.first + 1000 - now
          : _starts.length >= 4
          ? _starts.elementAt(_starts.length - 4) + 200 - now
          : 0;
      if (delay <= 0) return;
      await Future<void>.delayed(Duration(milliseconds: delay));
    }
  }

  MapFailure? _reason;
  void pause(Duration duration, MapFailure reason) {
    final until = DateTime.now().add(duration);
    if (_blockedUntil == null || _blockedUntil!.isBefore(until)) {
      _blockedUntil = until;
      _reason = reason;
    }
  }

  void charge(bool tile, DateTime now, {int credits = 1}) {
    final day = DateTime.utc(now.year, now.month, now.day);
    if (_day != day) {
      _day = day;
      _units = 0;
      _places = 0;
    }
    if (_blockedUntil?.isAfter(now) ?? false) {
      throw _reason!;
    }
    final units = tile ? 1 : 4 * credits;
    if (_units + units > 10000) {
      throw const MapFailure('Local map limit reached. Try tomorrow.');
    }
    _units += units;
  }

  int _lastStart = -1000, _routeUntil = 0;

  // A motorcycle request costs four credits. Give it its own second,
  // including a quiet window before it starts, across both existing queues.
  Future<void> reserveMotorcycle(bool Function() cancelled) async {
    final pending = Future.wait([_tiles, _searches]);
    final slot = Completer<void>();
    _tiles = _searches = slot.future;
    try {
      await pending;
      final wait = _lastStart + 1000 - _clock.elapsedMilliseconds;
      if (!cancelled() && wait > 0) {
        await Future<void>.delayed(Duration(milliseconds: wait));
      }
      if (cancelled()) throw http.RequestAbortedException();
      charge(false, DateTime.now().toUtc(), credits: 4);
      _lastStart = _clock.elapsedMilliseconds;
      _routeUntil = _lastStart + 1000;
    } finally {
      slot.complete();
    }
  }

  Future<void> reserve(
    bool tile,
    bool Function() cancelled, {
    bool place = false,
    bool Function()? background,
  }) async {
    // Background samples wait outside the queue so a new foreground
    // search can take the next slot. Bound deferrals to avoid starvation.
    for (var i = 0; i < 3 && background?.call() == true; i++) {
      final tail = _searches;
      await tail;
      if (cancelled()) throw http.RequestAbortedException();
      if (identical(tail, _searches)) break;
    }
    final slot = Completer<void>();
    final previous = tile ? _tiles : _searches;
    if (tile) {
      _tiles = slot.future;
    } else {
      _searches = slot.future;
    }
    await previous;
    try {
      final wait = _routeUntil - _clock.elapsedMilliseconds;
      if (!cancelled() && wait > 0) {
        await Future<void>.delayed(Duration(milliseconds: wait));
      }
      if (tile && !cancelled()) await _waitForTiles();
      if (cancelled()) throw http.RequestAbortedException();
      final now = DateTime.now().toUtc();
      if (place) reservePlace(now);
      charge(tile, now);
      if (place) _places++;
      _lastStart = _clock.elapsedMilliseconds;
      if (tile) _starts.addLast(_clock.elapsedMilliseconds);
    } catch (_) {
      slot.complete();
      rethrow;
    }
    if (tile) {
      slot.complete();
    } else {
      Timer(const Duration(milliseconds: 500), slot.complete);
    }
  }
}

class MapClient extends http.BaseClient {
  MapClient(this.key, {http.Client? transport, MapBudget? budget})
    : _placesTransport =
          transport ??
          IOClient(
            HttpClient()
              ..idleTimeout = const Duration(minutes: 2)
              ..connectionTimeout = const Duration(seconds: 22),
          ),
      _transport =
          transport ??
          IOClient(
            HttpClient()
              ..idleTimeout = const Duration(seconds: 30)
              ..connectionTimeout = const Duration(seconds: 8),
          ),
      budget = budget ?? _shared;
  static final _shared = MapBudget();
  final MapBudget budget;
  final suggestions = SuggestionCache();
  final String key;
  final http.Client _transport;
  final http.Client _placesTransport;
  bool _closed = false;
  Completer<void>? _search;
  final _activeTiles = <Future<void>>{};
  final loadingTiles = ValueNotifier(false);
  final offline = ValueNotifier(false);
  int _pending = 0;
  Timer? _loadingDelay;

  void cancelSearch() {
    _search?.complete();
    _search = null;
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _loadingDelay?.cancel();
    loadingTiles.dispose();
    offline.dispose();
    cancelSearch();
    suggestions.clear();
    _transport.close();
    if (!identical(_transport, _placesTransport)) _placesTransport.close();
  }

  // Attach the key only at the transport boundary so image cache keys,
  // widget diagnostics and errors never need the authenticated URL.
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_closed) throw http.RequestAbortedException();
    // flutter_map has already checked its tile cache at this point.
    if (offline.value) {
      throw const MapFailure('Offline · Map data unavailable.');
    }
    if (request.url.host != 'maps.geoapify.com') return _send(request);
    if (++_pending == 1) {
      _loadingDelay = Timer(
        const Duration(milliseconds: 500),
        () => loadingTiles.value = true,
      );
    }
    try {
      return await _send(request);
    } finally {
      if (--_pending == 0 && !_closed) {
        _loadingDelay?.cancel();
        loadingTiles.value = false;
      }
    }
  }

  Future<http.StreamedResponse> sendPlaces(
    Uri url,
    Future<void> abort,
    bool Function() interactive,
  ) => _send(
    http.AbortableRequest('GET', url, abortTrigger: abort),
    interactive: interactive,
  );

  Future<http.StreamedResponse> _send(
    http.BaseRequest request, {
    bool Function()? interactive,
  }) async {
    if (_closed) throw http.RequestAbortedException();
    if (offline.value) {
      throw const MapFailure('Offline · Map data unavailable.');
    }
    final url = request.url;
    final tile = url.host == 'maps.geoapify.com';
    if (key.isEmpty ||
        url.scheme != 'https' ||
        (!tile && url.host != 'api.geoapify.com')) {
      throw const MapFailure('Map configuration unavailable.');
    }
    final abort = request is http.AbortableRequest
        ? request.abortTrigger
        : null;
    var obsolete = false;
    abort?.then((_) => obsolete = true);
    bool cancelled() => _closed || obsolete || offline.value;
    final place = url.path == '/v2/places';
    final elapsed = place ? (Stopwatch()..start()) : null;
    for (var attempt = 0; ; attempt++) {
      final queued = mapDiagnostics ? MapDiagnostics.ms : 0;
      final id = !mapDiagnostics
          ? 0
          : tile
          ? MapDiagnostics.tileId(url.toString())
          : MapDiagnostics.nextSearchId();
      int? started;
      // Retries pass through the same quota and spacing as first attempts.
      final slot = Completer<void>();
      if (tile) {
        // Wait outside the network timeout. A search never waits for a tile.
        while (_activeTiles.length >= 6) {
          if (cancelled()) throw http.RequestAbortedException();
          await Future.any(_activeTiles);
        }
        _activeTiles.add(slot.future);
      }
      final stop = Completer<void>();
      void cancel() {
        if (!stop.isCompleted) stop.complete();
      }

      abort?.then((_) => cancel());
      try {
        await budget.reserve(
          tile,
          cancelled,
          place: place,
          background: interactive == null ? null : () => !interactive(),
        );
        if (cancelled()) throw http.RequestAbortedException();
        if (mapDiagnostics) {
          started = MapDiagnostics.ms;
          if (!tile) {
            MapDiagnostics.log('request $id ${place ? "places" : "suggest"}');
          }
          MapDiagnostics.log(
            'start $id $attempt ${started - queued} ${_activeTiles.length} ${budget.credits}',
          );
        }
        final timeout = tile
            ? Duration(seconds: attempt == 0 ? 6 : 15)
            : url.path == '/v2/places'
            ? const Duration(seconds: 25)
            : Duration(seconds: attempt == 0 ? 3 : 10);
        final result = await _download(
          request,
          tile,
          stop.future,
          standardResolution: tile && attempt == 1,
        ).timeout(timeout);
        if (mapDiagnostics) {
          MapDiagnostics.log(
            'end $id ${result.statusCode} ${MapDiagnostics.ms - started!} ${result.contentLength}',
          );
        }
        return result;
      } on MapFailure {
        if (mapDiagnostics && started != null) {
          MapDiagnostics.log('end $id denied ${MapDiagnostics.ms - started}');
        }
        rethrow;
      } catch (error) {
        if (mapDiagnostics && started != null) {
          final reason = cancelled()
              ? 'cancel'
              : error is TimeoutException
              ? 'timeout'
              : error is SocketException
              ? 'socket'
              : error is FormatException
              ? 'format'
              : 'transport';
          MapDiagnostics.log('end $id $reason ${MapDiagnostics.ms - started}');
        }
        if (cancelled()) throw http.RequestAbortedException();
        // Retry one quick transient failure for a user waiting on Places.
        // Never double the full timeout or retry denials, invalid data or TLS.
        final retryPlace =
            place &&
            interactive?.call() == true &&
            elapsed!.elapsed < const Duration(seconds: 4) &&
            (error is SocketException || error is _ServerUnavailable);
        if ((place && !retryPlace) ||
            error is HandshakeException ||
            attempt >= (tile ? 2 : 1)) {
          throw _transportFailure(error, tile);
        }
      } finally {
        cancel();
        if (tile) {
          _activeTiles.remove(slot.future);
          slot.complete();
        }
      }
      await Future<void>.delayed(
        Duration(milliseconds: attempt == 0 ? 400 : 1200),
      );
    }
  }

  Future<http.StreamedResponse> _download(
    http.BaseRequest request,
    bool tile,
    Future<void> abort, {
    required bool standardResolution,
  }) async {
    // Both variants cover exactly the same XYZ extent. Avoid validating a
    // different representation with the high-resolution tile's ETag.
    final original = request.url;
    final url = standardResolution
        ? original.replace(path: original.path.replaceFirst('@2x.png', '.png'))
        : original;
    final authenticated =
        http.AbortableRequest(
            'GET',
            url.replace(
              queryParameters: {...url.queryParameters, 'apiKey': key},
            ),
            abortTrigger: abort,
          )
          ..followRedirects = false
          ..headers.addAll(request.headers);
    if (url != original) {
      authenticated.headers.remove('if-none-match');
      authenticated.headers.remove('if-modified-since');
    }
    final sent = mapDiagnostics ? MapDiagnostics.ms : 0;
    final transport = original.path == '/v2/places'
        ? _placesTransport
        : _transport;
    final response = await transport.send(authenticated);
    if (mapDiagnostics && !tile) {
      MapDiagnostics.log(
        'headers ${original.path == "/v2/places" ? "places" : "suggest"} ${MapDiagnostics.ms - sent}',
      );
    }
    if (response.statusCode != 200 && response.statusCode != 304) {
      if (mapDiagnostics) MapDiagnostics.log('http ${response.statusCode}');
      final status = response.statusCode;
      if ([401, 402, 403, 429].contains(status)) {
        // Only inspect a bounded error excerpt. Never show or log provider text.
        var detail = '';
        try {
          final bytes = await response.stream.first.timeout(
            const Duration(milliseconds: 600),
          );
          detail = utf8
              .decode(bytes.take(2048).toList(), allowMalformed: true)
              .toLowerCase();
        } catch (_) {
          // HTTP status still provides a fallback for empty error bodies.
        }
        final exhausted =
            detail.contains('quota exceeded') ||
            detail.contains('daily limit') ||
            detail.contains('insufficient credits') ||
            detail.contains('out of credits');
        final invalid =
            status == 401 ||
            detail.contains('invalid api key') ||
            detail.contains('invalid key');
        final failure = invalid
            ? const MapFailure('Map API key rejected. Check the configuration.')
            : exhausted
            ? const MapFailure('Map provider quota exhausted. Try after reset.')
            : status == 429
            ? const MapFailure('Too many map requests. Try again later.')
            : const MapFailure(
                'Map access denied. Check project restrictions.',
              );
        final retry = response.headers['retry-after'];
        var seconds = int.tryParse(retry ?? '');
        if (retry != null && seconds == null) {
          try {
            seconds = HttpDate.parse(
              retry,
            ).difference(DateTime.now()).inSeconds;
          } catch (_) {}
        }
        final pause = original.path == '/v2/places'
            ? budget.pausePlaces
            : budget.pause;
        pause(
          Duration(
            seconds: seconds != null && seconds > 0
                ? seconds
                : exhausted
                ? 900
                : status == 429
                ? 60
                : 30,
          ),
          failure,
        );
        throw failure;
      }
      await response.stream.listen(null).cancel();
      if (status == 408 || status == 504) {
        throw TimeoutException('Map provider timeout');
      }
      if (status >= 500) throw _ServerUnavailable();
      throw const MapFailure('Map service unavailable. Try later.');
    }
    // Read through the end of the response before flutter_map caches it.
    // A dropped connection can otherwise leave an incomplete PNG on disk.
    var size = 0;
    final bytes = await http.ByteStream(
      response.stream.map((chunk) {
        if (original.path == '/v2/places' && (size += chunk.length) > 262144) {
          throw const MapFailure(
            'Place response too large. Try a smaller area.',
          );
        }
        return chunk;
      }),
    ).toBytes();
    if (tile && response.statusCode == 200 && !_completePng(bytes)) {
      throw const FormatException('Incomplete map tile');
    }
    final headers = Map.of(response.headers);
    if (url != original) {
      headers.remove('etag');
      headers.remove('last-modified');
      headers['cache-control'] = 'max-age=300';
    }
    return http.StreamedResponse(
      Stream.value(bytes),
      response.statusCode,
      headers: headers,
      request: request,
      contentLength: bytes.length,
    );
  }

  static bool _completePng(List<int> bytes) {
    const signature = [137, 80, 78, 71, 13, 10, 26, 10];
    const end = [0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130];
    return bytes.length >= 45 &&
        signature.asMap().entries.every((e) => bytes[e.key] == e.value) &&
        end.asMap().entries.every(
          (e) => bytes[bytes.length - end.length + e.key] == e.value,
        );
  }

  Future<List<Destination>> search(String query, LatLng center) async {
    cancelSearch();
    if (query.trim().length < 3) return [];
    final cached = suggestions.lookup(query, center);
    if (cached.exact) return cached.places;
    final url = Uri.https('api.geoapify.com', '/v1/geocode/autocomplete', {
      'text': query.trim(),
      'format': 'json',
      'lang': 'en',
      'limit': '5',
      'filter': 'countrycode:ph',
      'bias': _area(center),
    });
    final pending = _search = Completer<void>();
    final request = http.AbortableRequest(
      'GET',
      url,
      abortTrigger: pending.future,
    );
    final http.Response response;
    try {
      response = await http.Response.fromStream(await send(request));
      if (pending.isCompleted || _closed) throw http.RequestAbortedException();
    } finally {
      if (identical(_search, pending)) _search = null;
    }
    final dynamic data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map || data['results'] is! List) {
        throw const FormatException();
      }
    } on FormatException {
      throw const MapFailure('Unexpected search response. Tap to retry.');
    }
    final places = <Destination>[];
    for (final row in data['results'] as List) {
      if (row case {
        'formatted': String label,
        'lat': num lat,
        'lon': num lon,
      }) {
        if (label.trim().isNotEmpty && lat.abs() <= 85 && lon.abs() <= 180) {
          places.add((
            label: label,
            point: LatLng(lat.toDouble(), lon.toDouble()),
          ));
        }
      }
    }
    if (places.isEmpty && (data['results'] as List).isNotEmpty) {
      throw const MapFailure(
        'No usable coordinates returned. Try another search.',
      );
    }
    suggestions.remember(query, center, places);
    return places;
  }
}
