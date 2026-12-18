part of 'safety_location.dart';

/// Geolocator supplies the acquisition wall time. Anchor its age to Android
/// elapsedRealtime at first save. Never infer that a clock reset means a new fix.
class LocationClock {
  const LocationClock(this.wall, this.elapsed, this.boot);
  final int wall, elapsed, boot;
  static Future<LocationClock> sample() async {
    final values = await const MethodChannel(
      'guardme/location_clock',
    ).invokeMapMethod<String, int>('sample');
    return LocationClock(values!['wall']!, values['elapsed']!, values['boot']!);
  }
}

class SavedFix {
  const SavedFix(this.position, this.precision, this.source, this.anchor);
  final Position position;
  final LocationAccuracyStatus precision;
  final String source;
  final LocationClock anchor;
  String encode() => jsonEncode({
    'v': 1,
    'lat': position.latitude,
    'lon': position.longitude,
    'accuracy': position.accuracy,
    'acquired': position.timestamp.microsecondsSinceEpoch,
    'precision': precision.name,
    'source': source,
    'wall': anchor.wall,
    'elapsed': anchor.elapsed,
    'boot': anchor.boot,
  });
  factory SavedFix.decode(String raw) {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    if (m['v'] != 1 || !const ['device', 'android'].contains(m['source'])) {
      throw const FormatException('Invalid fix');
    }
    final p = Position(
      latitude: (m['lat'] as num).toDouble(),
      longitude: (m['lon'] as num).toDouble(),
      timestamp: DateTime.fromMicrosecondsSinceEpoch(
        m['acquired'] as int,
        isUtc: true,
      ),
      accuracy: (m['accuracy'] as num).toDouble(),
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
    return SavedFix(
      p,
      LocationAccuracyStatus.values.byName(m['precision']),
      m['source'],
      LocationClock(m['wall'], m['elapsed'], m['boot']),
    );
  }
  Duration? ageAt(LocationClock current) {
    final delta = current.elapsed - anchor.elapsed;
    final initial = anchor.wall - position.timestamp.millisecondsSinceEpoch;
    if (anchor.boot < 0 ||
        current.boot != anchor.boot ||
        delta < 0 ||
        initial < 0 ||
        anchor.elapsed < initial ||
        anchor.elapsed < 0 ||
        current.wall < position.timestamp.millisecondsSinceEpoch ||
        (current.wall - anchor.wall - delta).abs() > 2000) {
      return null;
    }
    return Duration(milliseconds: initial + delta);
  }
}

class LastKnownLocationStore {
  LastKnownLocationStore({
    this.storage = const SafetyStorage(),
    this.provider = const LocationProvider(),
    this.clock = LocationClock.sample,
  });
  final SafetyStorage storage;
  final LocationProvider provider;
  final Future<LocationClock> Function() clock;
  // One queue for the single encrypted key, including different page instances.
  static Future<void>? _tail;
  static int _generation = 0;
  int get generation => _generation;
  Future<T> _serial<T>(Future<T> Function() work) {
    final next = (_tail ?? Future<void>.value()).then((_) => work());
    late final Future<void> tail;
    tail = next.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_tail, tail)) _tail = null;
    });
    _tail = tail;
    return next;
  }

  Future<void> delete() {
    _generation++;
    return _serial(storage.deleteFix);
  }

  Future<LocationAccuracyStatus?> access() async {
    final permission = await provider.permission();
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      return null;
    }
    final value = await provider.precision();
    return value == LocationAccuracyStatus.precise ||
            value == LocationAccuracyStatus.reduced
        ? value
        : null;
  }

  Future<SavedFix?> _read(
    SafetySettings settings,
    LocationAccuracyStatus? allowed,
    LocationClock time,
  ) async {
    final raw = await storage.readFix();
    if (raw == null) return null;
    try {
      final saved = SavedFix.decode(raw);
      final age = saved.ageAt(time);
      if (settings.saveLocation &&
          allowed != null &&
          (saved.precision == LocationAccuracyStatus.precise ||
              saved.precision == LocationAccuracyStatus.reduced) &&
          age != null &&
          age < Duration(minutes: settings.retentionMinutes.clamp(5, 30)) &&
          validPosition(saved.position, 5000) &&
          (allowed == LocationAccuracyStatus.precise ||
              saved.precision == LocationAccuracyStatus.reduced)) {
        return saved;
      }
    } catch (_) {
      /* Remove malformed records without touching settings. */
    }
    await storage.deleteFix();
    return null;
  }

  Future<SavedFix?> inspect() => _serial(() async {
    if (await storage.readFix() == null) return null;
    final settings = await storage.read();
    if (!settings.saveLocation) {
      await storage.deleteFix();
      return null;
    }
    final allowed = await access();
    if (allowed == null) {
      await storage.deleteFix();
      return null;
    }
    return _read(settings, allowed, await clock());
  });
  Future<SavedFix?> eligible() async {
    final saved = await inspect();
    if (saved == null) return null;
    final age = saved.ageAt(await clock());
    return age != null && age <= const Duration(minutes: 5) ? saved : null;
  }

  Future<bool> save(
    Position p,
    LocationAccuracyStatus precision, {
    String source = 'device',
    int? requestGeneration,
    bool Function()? active,
  }) {
    final token = requestGeneration ?? generation;
    bool allowedNow() => token == generation && (active?.call() ?? true);
    return _serial(() async {
      if (!allowedNow() ||
          !validPosition(p, 5000) ||
          !const ['device', 'android'].contains(source)) {
        return false;
      }
      final settings = await storage.read();
      if (!settings.saveLocation) return false;
      final allowed = await access();
      if (allowed == null) {
        await storage.deleteFix();
        return false;
      }
      final time = await clock();
      final old = await _read(settings, allowed, time);
      if (precision != allowed || !await provider.enabled()) return false;
      final fix = SavedFix(p, precision, source, time);
      final age = fix.ageAt(time);
      if (age == null ||
          age > const Duration(minutes: 5) ||
          age >= Duration(minutes: settings.retentionMinutes.clamp(5, 30))) {
        return false;
      }
      if (old != null &&
          (old.position.timestamp.isAfter(p.timestamp) ||
              (old.position.timestamp.isAtSameMomentAs(p.timestamp) &&
                  old.position.accuracy <= p.accuracy))) {
        return false;
      }
      if (!allowedNow() ||
          !(await storage.read()).saveLocation ||
          !allowedNow()) {
        return false;
      }
      await storage.writeFix(fix.encode());
      if (!allowedNow() ||
          !(await storage.read()).saveLocation ||
          await access() != precision) {
        await storage.deleteFix();
        return false;
      }
      return true;
    });
  }
}
