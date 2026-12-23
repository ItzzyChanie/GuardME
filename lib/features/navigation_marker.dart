import 'dart:async';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../services/navigation.dart';
import '../services/route_model.dart';
import '../ui.dart';

/// Only the marker and compass subscribe to high-frequency direction changes.
class BearingController extends ValueNotifier<double?> {
  BearingController() : super(null);
  final filter = HeadingFilter();
  StreamSubscription<dynamic>? _sub;
  DateTime? _received;
  double? _compass;
  bool _hasFix = false;
  int _id = 0;

  void start(Position p) {
    stop();
    final id = _id;
    accept(p);
    _sub = const EventChannel('guardme/navigation_compass')
        .receiveBroadcastStream([p.latitude, p.longitude])
        .listen(
          (event) {
            if (id != _id) return;
            _received = DateTime.now();
            _compass = event is num ? event.toDouble() : null;
            if (_hasFix) value = filter.update(_compass);
          },
          onError: (_) {
            if (id == _id) forgetCompass();
          },
        );
  }

  void expire(DateTime now) {
    if (_received != null &&
        now.difference(_received!) > const Duration(seconds: 2)) {
      forgetCompass();
    }
  }

  void forgetCompass() {
    _compass = null;
    _received = null;
    value = filter.update(null);
  }

  void accept(Position? p) {
    final resume = !_hasFix && p != null;
    _hasFix = p != null;
    if (!_hasFix || resume) value = filter.update(_hasFix ? _compass : null);
  }

  void stop() {
    _id++;
    _sub?.cancel();
    _sub = null;
    accept(null);
    forgetCompass();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

class NavigationMarker extends StatelessWidget {
  const NavigationMarker({
    super.key,
    required this.point,
    required this.accuracy,
    required this.bearing,
    required this.uncertain,
  });
  final ValueListenable<LatLng> point;
  final ValueListenable<double?> bearing;
  final double accuracy;
  final bool uncertain;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ValueListenableBuilder<LatLng>(
      valueListenable: point,
      builder: (context, position, child) => Stack(
        children: [
          if (!uncertain && accuracy > 0 && accuracy <= 40)
            CircleLayer(
              circles: [
                CircleMarker(
                  point: position,
                  radius: accuracy,
                  useRadiusInMeter: true,
                  color: blue.withValues(alpha: .10),
                  borderColor: blue.withValues(alpha: .36),
                  borderStrokeWidth: 1.4,
                ),
              ],
            ),
          MarkerLayer(
            markers: [
              Marker(width: 48, height: 48, point: position, child: child!),
            ],
          ),
        ],
      ),
      child: Center(
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: uncertain ? muted : blue,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black26)],
          ),
          child: ValueListenableBuilder<double?>(
            valueListenable: bearing,
            builder: (_, heading, _) {
              if (uncertain || heading == null) {
                return Icon(
                  uncertain ? Icons.location_searching : Icons.circle,
                  color: Colors.white,
                  size: uncertain ? 22 : 13,
                  semanticLabel: uncertain
                      ? 'Last reliable fix'
                      : 'Current position',
                );
              }
              // MarkerLayer already applies camera rotation once.
              return Transform.rotate(
                key: const ValueKey('phone-heading-arrow'),
                angle: heading * math.pi / 180,
                child: const Icon(
                  Icons.navigation,
                  size: 29,
                  color: Colors.white,
                  semanticLabel: 'Phone heading',
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
}

/// No prediction. Suppress interpolation across signal gaps and GPS jumps.
bool interpolateFix(Position? previous, Position next, TravelMode mode) {
  if (previous == null || next.speed < .45 || !next.speed.isFinite) {
    return false;
  }
  final elapsed = next.timestamp.difference(previous.timestamp).inMilliseconds;
  if (elapsed <= 0 || elapsed > 4500) return false;
  final gap = meters(locationOf(previous), locationOf(next));
  return gap > 1 &&
      gap < (mode == TravelMode.walking ? 4 : 48) * elapsed / 1000 + 5;
}
