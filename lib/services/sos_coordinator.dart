import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'safety_location.dart';
import 'safety_services.dart';

enum SosState {
  idle,
  countdown,
  preparing,
  ready,
  simulated,
  noContacts,
  failed,
  cancelled,
}

class SosPayload {
  SosPayload({
    required this.id,
    required this.trigger,
    required this.created,
    required this.recipients,
    required this.location,
  }) : message = emergencyMessage(
         created,
         location.position,
         trigger: trigger,
         cachedAge: location.cached ? location.age : null,
         approximate: location.precision == LocationAccuracyStatus.reduced,
       );

  final String id, message;
  final SosTrigger trigger;
  final DateTime created;
  final List<TrustedContact> recipients;
  final LocationResult location;
}

abstract interface class SosDispatcher {
  Future<Handoff> dispatch(SosPayload payload);
}

// Deliberately has no platform channel or native communication dependency.
class SimulationDispatcher implements SosDispatcher {
  const SimulationDispatcher();
  @override
  Future<Handoff> dispatch(SosPayload payload) async {
    final numbers = <String>{};
    if (payload.id.isEmpty ||
        payload.recipients.isEmpty ||
        !payload.message.startsWith('[GuardME SOS]') ||
        payload.recipients.any(
          (c) =>
              !c.valid ||
              !c.selected ||
              !numbers.add(TrustedContact.normalizePhone(c.phone)!),
        )) {
      return Handoff.unavailable;
    }
    return Handoff.simulated;
  }
}

// One coordinator per modal. Terminal events cannot be restarted or reused.
class SosCoordinator extends ChangeNotifier {
  SosCoordinator({
    required List<TrustedContact> contacts,
    required this.readSettings,
    SafetyLocation? location,
    this.dispatcher = const SimulationDispatcher(),
    this.trigger = SosTrigger.manual,
  }) : _snapshot = SafetySettings(contacts: contacts).recipients,
       _location = location ?? SafetyLocation();

  final List<TrustedContact> _snapshot;
  final Future<SafetySettings> Function() readSettings;
  final SafetyLocation _location;
  final SosDispatcher dispatcher;
  final SosTrigger trigger;
  final _elapsed = Stopwatch();
  late final String id;
  late final DateTime created;
  Timer? _timer;
  SosState _state = SosState.idle;
  SosState get state => _state;
  int remaining = 3;
  LocationResult? fix;
  SosPayload? payload;
  bool get active =>
      _state == SosState.countdown || _state == SosState.preparing;
  bool _disposed = false;

  void _set(SosState next) {
    _state = next;
    notifyListeners();
  }

  void start() {
    if (_disposed || _state != SosState.idle) return;
    created = DateTime.now();
    final random = Random.secure();
    id = base64UrlEncode(List.generate(16, (_) => random.nextInt(256)));
    _elapsed.start();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      // Timer.tick includes missed intervals. Stopwatch also covers delayed callbacks.
      remaining = max(0, 3 - max(timer.tick, _elapsed.elapsed.inSeconds));
      if (remaining > 0) {
        notifyListeners();
        return;
      }
      timer.cancel();
      _elapsed.stop();
      _set(SosState.preparing);
      if (_state == SosState.preparing) unawaited(_prepare());
    });
    _set(SosState.countdown);
    if (active && _snapshot.isNotEmpty) unawaited(_location.get());
  }

  Future<void> _prepare() async {
    try {
      if (_snapshot.isEmpty) return _set(SosState.noContacts);
      final result = await _location.get();
      if (!active) return;
      final settings = await readSettings().timeout(const Duration(seconds: 3));
      if (!active) return;
      final current = settings.recipients;
      final eligible = List<TrustedContact>.unmodifiable(
        current.where(
          (c) => _snapshot.any((old) => old.id == c.id && old.phone == c.phone),
        ),
      );
      fix = _location.refresh(result);
      if (eligible.isEmpty) return _set(SosState.noContacts);
      final alert = SosPayload(
        id: id,
        created: created,
        trigger: trigger,
        recipients: eligible,
        location: fix!,
      );
      payload = alert;
      _set(SosState.ready);
      if (_disposed || state != SosState.ready) return;
      final outcome = await dispatcher
          .dispatch(alert)
          .timeout(const Duration(seconds: 3));
      if (!_disposed && state == SosState.ready) {
        _set(
          outcome == Handoff.simulated ? SosState.simulated : SosState.failed,
        );
      }
    } catch (_) {
      if (!_disposed && state != SosState.cancelled) _set(SosState.failed);
    }
  }

  void cancel() {
    if (_disposed || (!active && state != SosState.ready)) return;
    _stop();
    _set(SosState.cancelled);
  }

  void _stop() {
    _timer?.cancel();
    _elapsed.stop();
    _location.cancel();
    payload = null;
    fix = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    _state = SosState.cancelled;
    super.dispose();
  }
}
