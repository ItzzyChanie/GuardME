import 'dart:async';
import 'package:geolocator/geolocator.dart';

enum LocationIssue { permission, blocked, disabled, unavailable, timeout }

class LocationResult {
  const LocationResult.missing(this.issue)
    : position = null,
      cached = false,
      age = Duration.zero,
      precision = null;
  const LocationResult.fix(this.position, this.cached, this.age, this.precision)
    : issue = null;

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

// A single foreground request. A subscription lets us stop at the first
// usable fix, on cancellation, or at the overall deadline.
class SafetyLocation {
  SafetyLocation({
    this.provider = const LocationProvider(),
    this.budget = const Duration(seconds: 6),
    this.fresh = const Duration(seconds: 30),
    this.maxAge = const Duration(minutes: 5),
    this.maxError = 5000,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;
  final LocationProvider provider;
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
      _deadline = Timer(budget, () => _fallback(LocationIssue.timeout));
      unawaited(_start());
    }
    return _result.future;
  }

  bool _usable(Position p, Duration age) =>
      !p.isMocked &&
      p.latitude.abs() <= 90 &&
      p.longitude.abs() <= 180 &&
      p.accuracy > 0 &&
      p.accuracy <= maxError &&
      !age.isNegative &&
      age <= maxAge;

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
      _cacheDone = false;
      unawaited(_readCache());
      _subscription = provider.positions().listen(
        (p) {
          if (_result.isCompleted) return;
          final age = now().difference(p.timestamp);
          if (!_usable(p, age)) return;
          if (age <= fresh) {
            _finish(LocationResult.fix(p, false, age, _precision));
          } else {
            _remember(p);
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

  bool _cacheDone = true, _ended = false;
  Future<void> _readCache() async {
    try {
      final p = await provider.last();
      if (!_result.isCompleted && p != null) _remember(p);
    } catch (_) {
      // Last-known location is optional.
    } finally {
      _cacheDone = true;
      if (_ended) _fallback(LocationIssue.unavailable);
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

  void _remember(Position p) {
    if (_usable(p, now().difference(p.timestamp)) &&
        (_cache == null || p.timestamp.isAfter(_cache!.timestamp))) {
      _cache = p;
    }
  }

  void _streamEnded() {
    _ended = true;
    if (_cacheDone) {
      _fallback(LocationIssue.unavailable);
    }
  }

  void _fallback(LocationIssue issue) {
    if (_result.isCompleted) return;
    final p = _cache;
    _finish(
      p == null
          ? LocationResult.missing(issue)
          : refresh(LocationResult.fix(p, true, Duration.zero, _precision)),
    );
  }

  void cancel() =>
      _finish(const LocationResult.missing(LocationIssue.unavailable));

  void _finish(LocationResult result) {
    if (_result.isCompleted) return;
    _result.complete(result);
    _deadline?.cancel();
    _cache = null;
    unawaited(_subscription?.cancel().catchError((Object _) {}));
  }
}
