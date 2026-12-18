import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'safety_location.dart';

/// Only slow down after two distinct reliable fixes suggest no movement.
Duration refreshInterval(Position? previous, Position? current) {
  const normal = Duration(minutes: 1);
  if (current == null ||
      previous == null ||
      !current.timestamp.isAfter(previous.timestamp) ||
      current.timestamp.difference(previous.timestamp) >
          const Duration(minutes: 5) ||
      current.accuracy > 50 ||
      previous.accuracy > 50 ||
      !current.speed.isFinite ||
      current.speed < 0 ||
      current.speed >= 0.8) {
    return normal;
  }
  final meters = Geolocator.distanceBetween(
    previous.latitude,
    previous.longitude,
    current.latitude,
    current.longitude,
  );
  return meters <= 15 ? const Duration(minutes: 3) : normal;
}

/// One owner for periodic location requests. This has no SMS dependency.
class AutomaticLocation extends ChangeNotifier {
  AutomaticLocation(this.store, {this.create});
  final LastKnownLocationStore store;
  final SafetyLocation Function()? create;
  Timer? _timer;
  SafetyLocation? _request;
  bool _running = false;
  int _epoch = 0;
  String status = 'Off';
  static const channel = MethodChannel('guardme/refresh');
  bool _starting = false;
  bool get running => _running;
  static Future<bool> _call(String method) async {
    try {
      return await channel.invokeMethod<bool>(method) == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestAccess() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) &&
        await _call('permission');
  }

  Future<void> enable() async {
    if (_running || _starting) return;
    _starting = true;
    final token = ++_epoch;
    final started = await _call('start');
    for (var i = 0; started && token == _epoch && i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (token != _epoch) return;
      if (await _call('active') && token == _epoch) {
        _starting = false;
        _setRunning(true);
        return;
      }
    }
    if (token != _epoch) return;
    disable();
    status = 'Paused. Check location and notification permissions.';
    notifyListeners();
  }

  void disable() {
    if (!_starting && !_running) return;
    _starting = false;
    _epoch++;
    _setRunning(false);
    unawaited(_call('stop'));
  }

  void _setRunning(bool enabled) {
    if (enabled == _running) return;
    _running = enabled;
    _epoch++;
    _timer?.cancel();
    _request?.cancel();
    _request = null;
    if (enabled) {
      unawaited(_refresh(_epoch));
    } else {
      status = 'Paused';
      notifyListeners();
    }
  }

  Future<void> _refresh(int epoch) async {
    if (epoch != _epoch) return;
    status = 'Checking location…';
    notifyListeners();
    final timer = Stopwatch()..start();
    var interval = const Duration(minutes: 1);
    try {
      final active = await _call('active');
      if (epoch != _epoch) return;
      if (!active) {
        disable();
        await store.inspect();
        return;
      }
      final previous = await store.eligible();
      if (epoch != _epoch) return;
      final location = _request =
          create?.call() ?? SafetyLocation(store: store);
      final fix = await location.authorized(await location.get());
      if (epoch != _epoch) return;
      if (fix.issue == LocationIssue.permission ||
          fix.issue == LocationIssue.blocked) {
        await store.inspect();
      }
      final updated = await location.retain(fix);
      if (epoch != _epoch) return;
      if (updated && !fix.cached) {
        interval = refreshInterval(previous?.position, fix.position);
      }
      status = updated
          ? 'Location saved'
          : fix.position == null
          ? fix.detail
          : 'No newer location saved';
    } catch (_) {
      if (epoch != _epoch) return;
      status = 'Could not refresh location';
    }
    if (epoch != _epoch) return;
    _request = null;
    status += ' · Next check in ${interval.inMinutes} min';
    final remaining = interval - timer.elapsed;
    _timer = Timer(
      remaining.isNegative ? interval : remaining,
      () => _refresh(epoch),
    );
    notifyListeners();
  }

  @override
  void dispose() {
    disable();
    _epoch++;
    super.dispose();
  }
}
