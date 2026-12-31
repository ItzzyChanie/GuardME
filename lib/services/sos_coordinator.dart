import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import 'history.dart';
import 'link_free_sms.dart';
import 'safety_location.dart';
import 'safety_services.dart';

part 'emergency_sms.dart';

const fallChannel = MethodChannel('guardme/fallTest');
final interruptedFall = ValueNotifier<int?>(null);

Future<bool> fallRequest(String method, [Object? args]) async {
  try {
    return await fallChannel.invokeMethod<bool>(method, args) == true;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

const shakeChannel = MethodChannel('guardme/shake');
const supervised = bool.fromEnvironment('GUARDME_SUPERVISED');

bool isSosShortcut(SosTrigger trigger) =>
    trigger == SosTrigger.quickSettings ||
    trigger == SosTrigger.homeScreenWidget;

bool supportsLiveTrigger(SosTrigger trigger, {int? voiceId, int? fallId}) =>
    (trigger == SosTrigger.impact &&
        fallId != null &&
        fallId > 0 &&
        voiceId == null) ||
    (trigger == SosTrigger.voice && voiceId != null && voiceId > 0) ||
    trigger == SosTrigger.manual ||
    (kReleaseMode && (trigger == SosTrigger.shake || isSosShortcut(trigger)));

enum SosState {
  idle,
  countdown,
  preparing,
  ready,
  disabled,
  singleRequired,
  submitting,
  awaiting,
  sent,
  delivered,
  deliveryFailed,
  partial,
  unknown,
  simulated,
  noContacts,
  failed,
  cancelled,
}

class SosPayload {
  SosPayload({
    required this.id,
    this.voiceId,
    this.fallId,
    required this.trigger,
    required this.created,
    required this.recipients,
    required this.location,
  }) : message = kDebugMode
           ? profileD(location, created)
           : emergencyMessage(
               created,
               location.position,
               trigger: trigger,
               cachedAge: location.cached ? location.age : null,
               approximate:
                   location.precision == LocationAccuracyStatus.reduced,
             );

  final String id, message;
  final int? voiceId, fallId;
  final SosTrigger trigger;
  final DateTime created;
  final List<TrustedContact> recipients;
  final LocationResult location;
}

class SosDispatchResult {
  SosDispatchResult(this.sosPayload, List<SmsOutcome> rows)
    : perRecipientResults = List.unmodifiable(
        rows.map(
          (r) => (
            contact: r.contact,
            confirmed: r.sent,
            delivered: r.delivered,
            pending: r.pending,
            unknown: r.unknown,
            modemError: r.modemError,
            deliveryFailed: r.deliveryFailed,
            issue: r.issue,
            detail: r.detail,
          ),
        ),
      ),
      failureReasons = Map.unmodifiable({
        for (final row in rows)
          if (!row.sent || row.deliveryFailed) row.contact.id: row.detail,
      });

  final SosPayload sosPayload;
  final List<
    ({
      TrustedContact contact,
      bool confirmed,
      bool delivered,
      bool pending,
      bool unknown,
      bool modemError,
      bool deliveryFailed,
      String? issue,
      String detail,
    })
  >
  perRecipientResults;
  final Map<String, String> failureReasons;
  int get confirmedCount =>
      perRecipientResults.where((row) => row.confirmed).length;
  int get unconfirmedCount => perRecipientResults.length - confirmedCount;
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
        !payload.message.startsWith(
          kDebugMode ? testHeader : emergencyOpening,
        ) ||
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
    this.expectedSub = const int.fromEnvironment(
      'GUARDME_TEST_SUB',
      defaultValue: -1,
    ),
    this.onOfflineSmsCompleted,
    this.restoreMode,
    this.testMode = true,
    this.fallId,
    this.voiceId,
    this.authorized = false,
    int countdownSeconds = 3,
    this.dispatcher = const SimulationDispatcher(),
    this.trigger = SosTrigger.manual,
  }) : duration = SafetySettings.durations.contains(countdownSeconds)
           ? countdownSeconds
           : 3,
       _snapshot = SafetySettings(contacts: contacts).recipients,
       _location = location ?? SafetyLocation();

  final List<TrustedContact> _snapshot;
  final Future<SafetySettings> Function() readSettings;
  final SafetyLocation _location;
  final SosDispatcher dispatcher;
  final ValueChanged<SosDispatchResult>? onOfflineSmsCompleted;
  SosDispatchResult? offlineResult;
  final int expectedSub;
  final Future<void> Function()? restoreMode;
  final int? fallId;
  final bool testMode, authorized;
  late final sms = AndroidSmsDispatcher(
    readSettings,
    (state) {
      if (!_disposed && this.state != SosState.cancelled) _set(state);
    },
    expectedSub: expectedSub,
    locationTest: kDebugMode,
    refreshFix: _location.refresh,
    authorizeFix: _location.authorized,
    restoreMode: restoreMode,
  );
  final int? voiceId;
  final SosTrigger trigger;
  final _elapsed = Stopwatch();
  final _acquisition = Stopwatch();
  Future<LocationResult>? _pendingFix;
  int? countdownMs, locationMs, submissionMs, totalMs;

  Future<LocationResult> _acquire() async {
    _acquisition.start();
    try {
      return await _location.get();
    } catch (_) {
      return const LocationResult.missing(LocationIssue.unavailable);
    } finally {
      _acquisition.stop();
      locationMs = _acquisition.elapsedMilliseconds;
    }
  }

  late final String id;
  late final DateTime created;
  Timer? _timer;
  SosState _state = SosState.idle;
  SosState get state => _state;
  final int duration;
  late int remaining = duration;
  bool get disabledShake => trigger == SosTrigger.shake && !authorized;
  LocationResult? fix;
  SosPayload? payload;
  bool get active =>
      _state == SosState.countdown || _state == SosState.preparing;
  bool _disposed = false;

  String? _lastRecord;
  void _record(SosState next, {bool interrupted = false}) {
    final location = sms.preparedFix ?? fix;
    final record = jsonEncode({
      'id': id,
      'created': created.millisecondsSinceEpoch,
      'method': trigger.name,
      'test': testMode || next == SosState.simulated,
      'state': next.name,
      'active':
          !interrupted &&
          (active ||
              next == SosState.ready ||
              next == SosState.submitting ||
              next == SosState.awaiting),
      'countdownComplete': countdownMs != null,
      'location': location == null
          ? 'Not recorded'
          : location.position == null
          ? 'Unavailable'
          : location.source,
      'issues': [for (final row in sms.outcomes) row.issue ?? 'submitted'],
    });
    if (_lastRecord == record) return;
    _lastRecord = record;
    unawaited(History.record(record));
  }

  void _set(SosState next) {
    if (next == SosState.submitting) {
      submissionMs ??= _elapsed.elapsedMilliseconds;
      sms.outcomes.last.submissionMs = _elapsed.elapsedMilliseconds;
    }
    if (next != SosState.countdown &&
        next != SosState.preparing &&
        next != SosState.ready &&
        next != SosState.submitting &&
        next != SosState.awaiting) {
      _elapsed.stop();
      totalMs = _elapsed.elapsedMilliseconds;
    }
    _state = next;
    _record(next);
    notifyListeners();
  }

  void start() {
    if (_disposed || _state != SosState.idle) return;
    if ((trigger == SosTrigger.voice || trigger == SosTrigger.impact) &&
        !testMode &&
        !supportsLiveTrigger(trigger, voiceId: voiceId, fallId: fallId)) {
      _state = SosState.disabled;
      notifyListeners();
      return;
    }
    created = DateTime.now();
    final random = Random.secure();
    id = base64UrlEncode(List.generate(16, (_) => random.nextInt(256)));
    _elapsed.start();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      // Timer.tick includes missed intervals. Stopwatch also covers delayed callbacks.
      remaining = max(
        0,
        duration - max(timer.tick, _elapsed.elapsed.inSeconds),
      );
      if (remaining > 0) {
        notifyListeners();
        return;
      }
      timer.cancel();
      countdownMs = _elapsed.elapsedMilliseconds;
      if (disabledShake) return _set(SosState.disabled);
      _set(SosState.preparing);
      if (_state == SosState.preparing) unawaited(_prepare());
    });
    _set(SosState.countdown);
    if (!disabledShake && active && _snapshot.isNotEmpty) {
      _pendingFix = _acquire();
    }
  }

  Future<void> _prepare() async {
    try {
      if (trigger == SosTrigger.impact) {
        final id = fallId;
        if (id == null ||
            (await readSettings().timeout(
                  const Duration(seconds: 3),
                )).testMode !=
                testMode ||
            !await fallRequest('valid', id) ||
            interruptedFall.value == id) {
          return cancel();
        }
        if (!active) return;
        if (testMode && _snapshot.isEmpty) return _set(SosState.simulated);
      }
      if (_snapshot.isEmpty) return _set(SosState.noContacts);
      final result = await _pendingFix!;
      if (!active) return;
      final settings = await readSettings().timeout(const Duration(seconds: 3));
      if (!active) return;
      if ((trigger == SosTrigger.voice || trigger == SosTrigger.impact) &&
          settings.testMode != testMode) {
        return cancel();
      }
      final current = settings.recipients;
      final eligible = List<TrustedContact>.unmodifiable(
        current.where(
          (c) => _snapshot.any((old) => old.id == c.id && old.phone == c.phone),
        ),
      );
      fix = await _location
          .authorized(result)
          .timeout(
            const Duration(milliseconds: 650),
            onTimeout: () =>
                const LocationResult.missing(LocationIssue.unavailable),
          );
      if (!active) return;
      if (!settings.saveLocation && fix!.source == 'GuardME') {
        fix = const LocationResult.missing(LocationIssue.unavailable);
      }
      if (settings.saveLocation && fix!.position != null) {
        unawaited(_location.retain(fix!));
      }
      if (eligible.isEmpty) return _set(SosState.noContacts);
      final alert = SosPayload(
        voiceId: testMode ? null : voiceId,
        fallId: testMode ? null : fallId,
        id: id,
        created: created,
        trigger: trigger,
        recipients: eligible,
        location: fix!,
      );
      payload = alert;
      _set(SosState.ready);
      if (_disposed || state != SosState.ready) return;
      if (trigger == SosTrigger.impact) {
        if (settings.testMode != testMode ||
            fallId == null ||
            !await fallRequest('valid', fallId) ||
            interruptedFall.value == fallId) {
          return cancel();
        }
        if (_disposed || state != SosState.ready) return;
      }
      if (testMode &&
          (trigger == SosTrigger.impact || trigger == SosTrigger.voice)) {
        final outcome = await const SimulationDispatcher().dispatch(alert);
        if (!_disposed && state == SosState.ready) {
          _set(
            outcome == Handoff.simulated ? SosState.simulated : SosState.failed,
          );
        }
        return;
      }
      if (!testMode && !settings.testMode) {
        if (!supportsLiveTrigger(trigger, voiceId: voiceId, fallId: fallId)) {
          return _set(SosState.disabled);
        }
        if (!settings.smsAuthorized || !authorized) {
          return _set(SosState.disabled);
        }
        if (kDebugMode &&
            (settings.recipients.length != 1 || eligible.length != 1)) {
          return _set(SosState.singleRequired);
        }
        await sms.dispatch(alert);
        if (!_disposed && state != SosState.cancelled) {
          offlineResult = SosDispatchResult(
            SosPayload(
              id: alert.id,
              trigger: alert.trigger,
              created: alert.created,
              recipients: List.unmodifiable(alert.recipients),
              location:
                  sms.preparedFix ??
                  const LocationResult.missing(LocationIssue.unavailable),
            ),
            sms.outcomes,
          );
          _set(sms.result);
          if (!_disposed) {
            try {
              onOfflineSmsCompleted?.call(offlineResult!);
            } catch (_) {
              // Observers cannot change submission state or expose payloads.
            }
          }
          // Shortcut hosts can record but cannot load encrypted history.
          if (!_disposed && sms.submitted && !isSosShortcut(trigger)) {
            _history = History.instance;
            _history!.addListener(_lateReport);
            _lateReport();
          }
        }
        return;
      }
      final outcome = await dispatcher
          .dispatch(alert)
          .timeout(const Duration(seconds: 3));
      if (!_disposed && state == SosState.ready) {
        _set(
          outcome == Handoff.simulated ? SosState.simulated : SosState.failed,
        );
      }
    } catch (_) {
      if (!_disposed && state != SosState.cancelled) {
        _set(sms.submitted ? SosState.unknown : SosState.failed);
      }
    }
  }

  History? _history;

  void _lateReport() {
    final event = _history?.find(id);
    if (_disposed || event == null || event.test) return;
    var changed = false;
    for (final (i, row) in sms.outcomes.indexed) {
      final stored = event.recipients.elementAtOrNull(i);
      if (stored != null && row.reconcile(stored)) changed = true;
    }
    if (changed) {
      // Android already persisted this receipt. Don't re-dispatch or rewrite it.
      final previous = offlineResult;
      if (previous != null) {
        offlineResult = SosDispatchResult(previous.sosPayload, sms.outcomes);
      }
      _state = sms.result;
      notifyListeners();
    }
  }

  void cancel() {
    sms.stopped = true;
    if (sms.submitted) return;
    if (_disposed || (!active && state != SosState.ready)) return;
    _stop();
    _set(SosState.cancelled);
  }

  void _stop() {
    _timer?.cancel();
    _elapsed.stop();
    _location.cancel();
    _pendingFix = null;
    sms.testBody = null;
    sms.preparedBody = null;
    sms.preparedFix = null;
    offlineResult = null;
    payload = null;
    fix = null;
  }

  @override
  void dispose() {
    if (_state != SosState.idle &&
        (active ||
            _state == SosState.ready ||
            _state == SosState.submitting ||
            _state == SosState.awaiting)) {
      _record(_state, interrupted: true);
    }
    _history?.removeListener(_lateReport);
    sms.closed = true;
    sms.stopped = true;
    _disposed = true;
    _stop();

    _state = SosState.cancelled;
    super.dispose();
  }
}
