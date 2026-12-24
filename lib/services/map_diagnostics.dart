import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';

/// Opt in at build time. No URLs, coordinates, query text or exception messages.
const mapDiagnostics = bool.fromEnvironment('GUARDME_MAP_DIAGNOSTICS');

class MapDiagnostics {
  static int _sequence = 0;
  static int nextSearchId() => --_sequence;
  static final _clock = Stopwatch()..start();
  static int get ms => _clock.elapsedMilliseconds;
  static final _ids = <String, int>{};
  static int tileId(String url) {
    if (_ids.length >= 256) _ids.clear();
    return _ids.putIfAbsent(url, () => _ids.length + 1);
  }

  static void log(String event) {
    if (!mapDiagnostics) return;
    final sample = 'GMPerf $ms $event';
    debugPrintSynchronously(sample);
  }
}

class MeasuredTileCache implements MapCachingProvider {
  final _cache = BuiltInMapCachingProvider.getOrCreateInstance();
  @override
  bool get isSupported => _cache.isSupported;
  @override
  Future<CachedMapTile?> getTile(String url) async {
    final start = MapDiagnostics.ms;
    final result = await _cache.getTile(url);
    final status = result == null
        ? 'miss'
        : result.metadata.isStale
        ? 'stale'
        : 'hit';
    MapDiagnostics.log(
      'disk ${MapDiagnostics.tileId(url)} $status ${MapDiagnostics.ms - start}',
    );
    return result;
  }

  @override
  Future<void> putTile({
    required String url,
    required CachedMapTileMetadata metadata,
    Uint8List? bytes,
  }) => _cache.putTile(url: url, metadata: metadata, bytes: bytes);
}
