import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'safety_services.dart';
import 'package:geolocator/geolocator.dart';

part 'last_known_location_store.dart';

bool validPosition(Position p, double maxError) =>
    !p.isMocked &&
    p.latitude.abs() <= 90 &&
    p.longitude.abs() <= 180 &&
    p.accuracy > 0 &&
    p.accuracy <= maxError;

enum LocationIssue { permission, blocked, disabled, unavailable, timeout }

class LocationResult {
  const LocationResult.missing(this.issue)
    : source = 'none',
      position = null,
      cached = false,
      age = Duration.zero,
      precision = null;
  const LocationResult.fix(
    this.position,
    this.cached,
    this.age,
    this.precision, {
    this.source = 'device',
  }) : issue = null;

  final String source;
  final LocationIssue? issue;
  final Position? position;
  final bool cached;
  final Duration age;
  final LocationAccuracyStatus? precision;

  String get detail {
    final p = position;
    if (p == null) {
      return switch (issue) {
        LocationIssue.permission => 'Location permission needed.',
        LocationIssue.blocked => 'Location permission blocked.',
        LocationIssue.disabled => 'Location is turned off.',
        LocationIssue.timeout => 'Location lookup timed out.',
        _ => 'Location unavailable.',
      };
    }
    final access = switch (precision) {
      LocationAccuracyStatus.reduced => 'Approximate access',
      LocationAccuracyStatus.precise => 'Precise access',
      _ => 'Access precision unknown',
    };
    return '${cached ? "Cached" : "Recent"} fix, ${age.inSeconds}s old at preparation. '
        '±${p.accuracy.ceil()} m. $access.';
  }
}

class LocationProvider {
  const LocationProvider();
  Future<bool> enabled() => Geolocator.isLocationServiceEnabled();
  Future<LocationPermission> permission() => Geolocator.checkPermission();
  Future<LocationAccuracyStatus> precision() =>
      Geolocator.getLocationAccuracy();
  Future<Position?> last() => Geolocator.getLastKnownPosition();
  Stream<Position> positions() => Geolocator.getPositionStream(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
  );
}

const profileD3 = kDebugMode && bool.fromEnvironment('GUARDME_D3');

// No synthetic positions. Keep permission and service checks on the real device.
class SavedOnlyProvider extends LocationProvider {
  const SavedOnlyProvider();
  @override
  Future<Position?> last() async => null;
  @override
  Stream<Position> positions() => Stream<Position>.multi((_) {});
}

// A single foreground request. A subscription lets us stop at the first
// usable fix, on cancellation, or at the overall deadline.
class SafetyLocation {
  SafetyLocation({
    this.onDevicePosition,
    this.provider = const LocationProvider(),
    this.store,
    this.budget = const Duration(seconds: 6),
    this.fresh = const Duration(seconds: 30),
    this.maxAge = const Duration(minutes: 5),
    this.maxError = 5000,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;
  final LastKnownLocationStore? store;
  final LocationProvider provider;
  // Optional early observation after service and permission checks. The
  // normal live result, fallback selection and deadline remain independent.
  final void Function(Position)? onDevicePosition;
  int? _generation;
  bool _cancelled = false;
  String _source = 'android';
  LocationAccuracyStatus? _cachedPrecision;
  final Duration budget, fresh, maxAge;
  final double maxError;
  final DateTime Function() now;
  final _result = Completer<LocationResult>();
  Timer? _deadline;
  StreamSubscription<Position>? _subscription;
  Position? _cache;
  LocationAccuracyStatus? _precision;
  bool _started = false;

  Future<LocationResult> get() {
    if (!_started && !_result.isCompleted) {
      _started = true;
      _generation = store?.generation;
      _deadline = Timer(budget, () => _fallback(LocationIssue.timeout));
      unawaited(_start());
    }
    return _result.future;
  }

  bool _usable(Position p, Duration age) =>
      validPosition(p, maxError) && !age.isNegative && age <= maxAge;

  // Recheck age when the countdown ends, including after a delayed frame.
  LocationResult refresh(LocationResult result) {
    final p = result.position;
    if (p == null) return result;
    final age = now().difference(p.timestamp);
    if (!_usable(p, age)) {
      return const LocationResult.missing(LocationIssue.unavailable);
    }
    return LocationResult.fix(
      p,
      result.cached || age > fresh,
      age,
      result.precision ?? _precision,
      source: result.source,
    );
  }

  Future<void> _start() async {
    try {
      final enabled = await provider.enabled();
      if (_result.isCompleted) return;
      if (!enabled) {
        return _finish(const LocationResult.missing(LocationIssue.disabled));
      }
      final permission = await provider.permission();
      if (_result.isCompleted) return;
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        return _finish(
          LocationResult.missing(
            permission == LocationPermission.deniedForever
                ? LocationIssue.blocked
                : LocationIssue.permission,
          ),
        );
      }
      unawaited(_readPrecision());
      _pendingCaches = store == null ? 1 : 2;
      unawaited(_readCache());
      if (store != null) unawaited(_readSaved());
      _subscription = provider.positions().listen(
        (p) {
          if (_result.isCompleted) return;
          final age = now().difference(p.timestamp);
          if (!_usable(p, age)) return;
          if (age <= fresh) {
            _finish(LocationResult.fix(p, false, age, _precision));
          } else {
            _remember(p, source: 'device');
          }
        },
        onError: (Object _) => _streamEnded(),
        onDone: _streamEnded,
        cancelOnError: true,
      );
    } catch (_) {
      _streamEnded();
    }
  }

  bool _ended = false;
  int _pendingCaches = 0;
  void _cacheFinished() {
    _pendingCaches--;
    if (_ended && _pendingCaches == 0) _fallback(LocationIssue.unavailable);
  }

  Future<void> _readSaved() async {
    try {
      final fix = await store!.eligible();
      if (!_result.isCompleted &&
          fix != null &&
          _generation == store!.generation) {
        _remember(fix.position, source: 'GuardME', precision: fix.precision);
      }
    } catch (_) {
      /* Encrypted storage failures must not block a fresh fix. */
    } finally {
      _cacheFinished();
    }
  }

  // Recheck access after asynchronous acquisition and before using coordinates.
  Future<LocationResult> authorized(LocationResult result) async {
    final cache = store;
    if (cache == null || result.position == null) return refresh(result);
    try {
      final permission = await cache.access().timeout(
        const Duration(milliseconds: 400),
      );
      if (permission == null ||
          (result.precision == LocationAccuracyStatus.precise &&
              permission != result.precision)) {
        await cache.delete();
        return const LocationResult.missing(LocationIssue.permission);
      }
      if (_cancelled ||
          (result.source == 'GuardME' &&
              (_generation != cache.generation ||
                  (await cache.eligible())?.position.timestamp !=
                      result.position!.timestamp))) {
        return const LocationResult.missing(LocationIssue.unavailable);
      }
      if (!await provider.enabled()) {
        return const LocationResult.missing(LocationIssue.disabled);
      }
      return refresh(
        LocationResult.fix(
          result.position,
          result.cached,
          result.age,
          result.precision ?? permission,
          source: result.source,
        ),
      );
    } catch (_) {
      return const LocationResult.missing(LocationIssue.unavailable);
    }
  }

  Future<bool> retain(LocationResult result) async {
    if (_cancelled ||
        store == null ||
        result.position == null ||
        result.precision == null ||
        result.source == 'GuardME') {
      return false;
    }
    try {
      return await store!.save(
        result.position!,
        result.precision!,
        source: result.source,
        requestGeneration: _generation,
        active: () => !_cancelled,
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> _readCache() async {
    try {
      final p = await provider.last();
      if (!_result.isCompleted && p != null) {
        _remember(p);
        if (identical(_cache, p)) onDevicePosition?.call(p);
      }
    } catch (_) {
      // Last-known location is optional.
    } finally {
      _cacheFinished();
    }
  }

  Future<void> _readPrecision() async {
    try {
      final value = await provider.precision();
      _precision = value;
    } catch (_) {
      // Accuracy in metres remains available even without permission metadata.
    }
  }

  void _remember(
    Position p, {
    String source = 'android',
    LocationAccuracyStatus? precision,
  }) {
    if (_usable(p, now().difference(p.timestamp)) &&
        (_cache == null ||
            p.timestamp.isAfter(_cache!.timestamp) ||
            (p.timestamp.isAtSameMomentAs(_cache!.timestamp) &&
                p.accuracy < _cache!.accuracy))) {
      _source = source;
      _cachedPrecision = precision;
      _cache = p;
    }
  }

  void _streamEnded() {
    _ended = true;
    if (_pendingCaches == 0) {
      _fallback(LocationIssue.unavailable);
    }
  }

  void _fallback(LocationIssue issue) {
    if (_result.isCompleted) return;
    final p = _cache;
    _finish(
      p == null
          ? LocationResult.missing(issue)
          : refresh(
              LocationResult.fix(
                p,
                true,
                Duration.zero,
                _cachedPrecision ?? _precision,
                source: _source,
              ),
            ),
    );
  }

  void cancel() {
    _cancelled = true;
    _finish(const LocationResult.missing(LocationIssue.unavailable));
  }

  void _finish(LocationResult result) {
    if (_result.isCompleted) return;
    _result.complete(result);
    _deadline?.cancel();
    _cache = null;
    unawaited(_subscription?.cancel().catchError((Object _) {}));
  }
}
