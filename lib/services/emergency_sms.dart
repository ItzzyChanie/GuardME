part of 'sos_coordinator.dart';

String smsSimLabel(Map<String, dynamic> status) {
  final slot = status['simSlot'];
  final carrier = status['carrier'];
  final label = slot is int && slot > 0
      ? 'Default SMS SIM $slot'
      : 'Default SMS SIM (slot unknown)';
  return '$label · ${carrier is String && carrier.trim().isNotEmpty ? carrier.trim() : "Carrier unknown"}';
}

enum SmsProfile { basic, location, multipart }

const profileA = '$testHeader Basic SMS test.';
String diagnosticBody(
  SmsProfile profile, {
  Position? location,
  DateTime? activation,
  bool cached = false,
  Duration age = Duration.zero,
  bool approximate = false,
}) => switch (profile) {
  SmsProfile.basic => profileA,
  SmsProfile.location =>
    location == null
        ? throw StateError('Location required')
        : linkFreeMessage(
            activation ?? location.timestamp,
            location,
            test: true,
            cachedAge: cached ? age : null,
            approximate: approximate,
          ),
  SmsProfile.multipart => List.generate(
    5,
    (i) => '$testHeader Multipart check ${i + 1}/5.',
  ).join('\n'),
};

String profileD(LocationResult fix, DateTime activation) => linkFreeMessage(
  activation,
  fix.position,
  test: true,
  cachedAge: fix.cached ? fix.age : null,
  approximate: fix.precision == LocationAccuracyStatus.reduced,
);

// Volatile single-use binding to the successful no-send rehearsal.
class D3Preview {
  static D3Preview? pending;
  D3Preview(TrustedContact contact, LocationResult fix)
    : id = contact.id,
      phone = contact.phone,
      acquired = fix.position!.timestamp;
  final String id, phone;
  final DateTime acquired;
  bool matches(TrustedContact contact, LocationResult fix) =>
      contact.id == id &&
      contact.phone == phone &&
      fix.source == 'GuardME' &&
      fix.cached &&
      fix.position?.timestamp == acquired &&
      !fix.age.isNegative &&
      fix.age <= const Duration(minutes: 5);
}

Future<List<String>> probeProfiles({String? preview}) async {
  if (!kDebugMode) return [];
  final sample = Position(
    latitude: 0,
    longitude: 0,
    timestamp: DateTime.utc(2026),
    accuracy: 14,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
  try {
    return await smsChannel
            .invokeListMethod<String>('probe', {
              'samples': [
                profileA,
                preview ??
                    diagnosticBody(SmsProfile.location, location: sample),
                profileD(
                  const LocationResult.missing(LocationIssue.timeout),
                  sample.timestamp,
                ),
                emergencyMessage(sample.timestamp, sample),
                'A' * 79 + '—',
              ],
            })
            .timeout(const Duration(seconds: 3)) ??
        [];
  } catch (_) {
    return [];
  }
}

const smsChannel = MethodChannel('guardme/emergency_sms');

const loadGuidance =
    'SMS could not be confirmed by your carrier. Make sure your active SIM has at least ₱1.00 regular load or an active All-Net text promo.';
const signalGuidance =
    'No cellular signal detected. Move to an open area or turn off Airplane Mode.';

const smsReasons = {
  'd3':
      'D3 requires the same eligible saved fix and recipient as the offline rehearsal. No SMS submitted.',
  'encoding': 'One GSM-7 SMS segment is required. Nothing submitted.',
  'unrequested': 'SMS permission required.',
  'denied': 'SMS permission denied.',
  'restricted':
      'Permission blocked or revoked. Check Android app settings or installer restrictions.',
  'granted': 'SMS permission granted.',
  'unsupported': 'SMS unsupported on this device.',
  'subscription':
      'Set a default SMS SIM in Android settings and check for changes.',
  'sim': 'Default SMS SIM unavailable or locked.',
  'radio': signalGuidance,
  'service': signalGuidance,
  'ready': 'Default SMS SIM ready. Coverage unconfirmed.',
  'blocked': 'Submission blocked.',
  'duplicate': 'This alert was already attempted. No repeat submission.',
  'unarmed': 'Profile D requires a new manual switch from Test Mode to live.',
  'cooldown': 'Another SOS was submitted within the last 30 seconds.',
  'failed': 'Transmission failed.',
  'cancelled': 'Cancelled before submission.',
  'disabled': 'Automatic Emergency SMS is disabled.',
  'invalid': 'Recipient or alert no longer eligible.',
  'unknown': 'SMS result unknown. Check before sending again.',
};

Future<Map<String, dynamic>> smsStatus({
  bool request = false,
  String? event,
}) async {
  try {
    return await smsChannel
            .invokeMapMethod<String, dynamic>(
              request ? 'request' : 'check',
              event == null ? null : {'event': event},
            )
            .timeout(Duration(seconds: request ? 90 : 3)) ??
        {};
  } catch (_) {
    return {};
  }
}

// 3GPP TS 23.040 §9.2.3.15. The delivery intent result code alone
// does not establish handset receipt. Keep the sent callback independent.
enum DeliveryState {
  pending,
  confirmed,
  temporary,
  permanent,
  temporaryFinal,
  unconfirmed,
  none,
}

class SmsOutcome {
  SmsOutcome(this.contact);
  int? submissionMs;
  final TrustedContact contact;
  String? key, issue;
  int waitSeconds = 0;
  List<String> parts = [];
  String? reference;
  final callbacks = <int, Map>{};
  bool finished = false;
  DeliveryState deliveryAt(int i) {
    if (parts[i] == 'delivered') return DeliveryState.confirmed;
    if (parts[i] != 'sent') return DeliveryState.none;
    final report = callbacks[i]?['delivery'];
    final status = report is Map ? report['tpStatus'] : null;
    if (status is int && status >= 0 && status < 128) {
      if (status == 0) return DeliveryState.confirmed;
      if (status < 32) return DeliveryState.unconfirmed;
      if (status < 64) return DeliveryState.temporary;
      if (status < 96) return DeliveryState.permanent;
      return DeliveryState.temporaryFinal;
    }
    return finished ? DeliveryState.unconfirmed : DeliveryState.pending;
  }

  Iterable<DeliveryState> get deliveries => parts.asMap().keys.map(deliveryAt);
  bool hasFinalReport(int index) =>
      parts[index] == 'sent' &&
      !const {
        DeliveryState.pending,
        DeliveryState.temporary,
      }.contains(deliveryAt(index));
  bool get deliveryFailed => deliveries.any(
    (s) => s == DeliveryState.permanent || s == DeliveryState.temporaryFinal,
  );
  String segmentLabel(int i) => switch (deliveryAt(i)) {
    DeliveryState.none => parts[i],
    DeliveryState.confirmed => 'delivered',
    DeliveryState.pending => 'sent, delivery pending',
    DeliveryState.temporary =>
      finished
          ? 'temporary delivery failure, final result unconfirmed'
          : 'temporary delivery failure, carrier still trying',
    DeliveryState.permanent => 'permanent delivery failure',
    DeliveryState.temporaryFinal =>
      'temporary delivery failure, carrier stopped trying',
    DeliveryState.unconfirmed => 'sent, delivery unconfirmed',
  };
  String get diagnostics {
    String describe(dynamic item) {
      if (item is! Map) {
        return finished ? 'No callback observed' : 'Pending';
      }
      if (item['history'] == true) {
        return item['tpStatus'] == null
            ? 'Late Android result ${item["code"]}'
            : 'Late TP-Status ${item["tpStatus"]}';
      }
      final utc = DateTime.fromMillisecondsSinceEpoch(
        item['timestamp'] as int,
        isUtc: true,
      );
      return '${item["name"]} (${item["code"]})'
          '${item["errorCode"] == null ? "" : " radio ${item["errorCode"]}"}'
          '${item["tpStatus"] == null ? "" : " TP-Status ${item["tpStatus"]}"}'
          '\n${utc.toIso8601String()} +${item["elapsed"]} ms';
    }

    return [
      reference ?? '',
      for (int i = 0; i < parts.length; i++)
        'Segment ${i + 1}/${parts.length} · ${segmentLabel(i)}\nSent callback: ${describe(callbacks[i]?["sent"])}\nDelivery callback: ${describe(callbacks[i]?["delivery"])}',
    ].join('\n\n');
  }

  bool get sent =>
      parts.isNotEmpty && parts.every((p) => p == 'sent' || p == 'delivered');
  bool get delivered =>
      sent && deliveries.every((s) => s == DeliveryState.confirmed);
  bool get waiting => parts.contains('waiting');
  bool get partial =>
      !sent && parts.any((p) => p == 'sent' || p == 'delivered');
  bool get unknown => issue == 'unknown' || parts.contains('unknown');
  bool get pending =>
      !finished &&
      key != null &&
      (waiting ||
          deliveries.any(
            (s) => s == DeliveryState.pending || s == DeliveryState.temporary,
          ));
  bool get modemError => callbacks.values.any(
    (item) => item['sent'] is Map && item['sent']['code'] == 16,
  );

  // All live sends are restricted to one segment on Android. A saved
  // callback may arrive after the initial wait, even if the panel stayed open.
  bool reconcile(RecipientStatus stored) {
    if (!finished || parts.length > 1 || (key == null && issue != 'unknown')) {
      return false;
    }
    final code = stored.receipt['sent'];
    if (code is! int) return false;
    final delivery = stored.receipt['delivery'];
    final current = callbacks[0] ?? const {};
    if (current['sent']?['code'] != null && current['sent']['code'] != code) {
      return false;
    }
    final oldReport = current['delivery']?['tpStatus'];
    if (current['sent'] != null &&
        (code != -1 ||
            delivery == null ||
            oldReport == delivery ||
            (oldReport is int &&
                (oldReport < 32 || oldReport >= 64 && oldReport < 128)))) {
      return false;
    }
    issue = null;
    parts = [
      code == -1
          ? (delivery == 0 ? 'delivered' : 'sent')
          : code == 2
          ? 'radio'
          : code == 4
          ? 'service'
          : 'failed',
    ];
    callbacks[0] = {
      'sent': current['sent'] ?? {'code': code, 'history': true},
      if (delivery != null) 'delivery': {'tpStatus': delivery, 'history': true},
    };
    return true;
  }

  String get detail {
    if (modemError) {
      return 'Modem error (Android 16). Check the SMS SIM and cellular service.';
    }
    if (unknown ||
        callbacks.values.any((entry) => entry['sent']?['code'] == 1)) {
      return loadGuidance;
    }
    if (parts.contains('radio') || parts.contains('service')) {
      return signalGuidance;
    }
    if (issue == 'cooldown') {
      return 'No SMS sent. At this attempt, $waitSeconds s remained in the 30-second gap. Start a new SOS after the gap.';
    }
    if (issue != null) return smsReasons[issue] ?? 'SMS unavailable.';
    if (parts.isEmpty) return 'Preparing';
    if (delivered) return 'Sent. Delivery confirmed';
    if (sent) {
      if (deliveries.contains(DeliveryState.permanent)) {
        return 'Sent. Permanent delivery failure. The carrier stopped trying.';
      }
      if (deliveries.contains(DeliveryState.temporaryFinal)) {
        return 'Sent. Temporary delivery failure. The carrier stopped trying.';
      }
      if (deliveries.contains(DeliveryState.temporary)) {
        return finished
            ? 'Sent. Temporary delivery failure. Final delivery unconfirmed.'
            : 'Sent. Temporary delivery failure. The carrier is still trying.';
      }
      return pending
          ? 'Sent. Delivery pending.'
          : 'Sent. Delivery unconfirmed.';
    }
    if (waiting && parts.every((p) => p == 'waiting')) {
      return 'Submitted. Waiting for transmission.';
    }
    if (parts.length == 1) return smsReasons[parts.single] ?? 'SMS failed.';
    final count = parts.where((p) => p == 'sent' || p == 'delivered').length;
    final reason = parts.where((p) => smsReasons.containsKey(p)).firstOrNull;
    return '$count/${parts.length} parts sent. ${waiting ? "Waiting for transmission." : ""} ${smsReasons[reason] ?? ""}';
  }
}

// Recheck only an explicit transient failure, once before any submission.
// A SIM-ready result needs no optional registration or signal information.
bool shouldRecheck(SosTrigger trigger, Map<String, dynamic> status) =>
    trigger == SosTrigger.shake &&
    status['permission'] == 'granted' &&
    (status['waitMs'] ?? 0) == 0 &&
    (status['service'] == 'radio' || status['service'] == 'service');

Future<Map<String, dynamic>> recheckService(
  Map<String, dynamic> initial,
  bool Function() stopped,
  Future<Map<String, dynamic>> Function() check,
) async {
  await Future<void>.delayed(const Duration(milliseconds: 250));
  if (stopped()) return initial;
  final next = await check().timeout(
    const Duration(milliseconds: 500),
    onTimeout: () => <String, dynamic>{},
  );
  if (next.isEmpty) return initial;
  if (initial['sub'] != null &&
      next['sub'] != initial['sub'] &&
      next['permission'] == 'granted') {
    return {...next, 'service': 'subscription'};
  }
  return next;
}

class AndroidSmsDispatcher implements SosDispatcher {
  AndroidSmsDispatcher(
    this.read,
    this.update, {
    // Eight 750 ms checks, then rely on the persistent Android receiver.
    this.polls = 8,
    this.locationTest = false,
    this.refreshFix,
    this.authorizeFix,
    this.restoreMode,
    this.expectedSub = const int.fromEnvironment(
      'GUARDME_TEST_SUB',
      defaultValue: -1,
    ),
  });
  final Future<SafetySettings> Function() read;
  final void Function(SosState) update;
  final int polls, expectedSub;
  final bool locationTest;
  final LocationResult Function(LocationResult)? refreshFix;
  final Future<LocationResult> Function(LocationResult)? authorizeFix;
  final Future<void> Function()? restoreMode;
  String? testBody;
  String? preparedBody;
  LocationResult? preparedFix;
  final outcomes = <SmsOutcome>[];
  bool stopped = false, started = false, submitted = false, closed = false;
  @override
  Future<Handoff> dispatch(SosPayload payload) async {
    if (!supportsLiveTrigger(
      payload.trigger,
      voiceId: payload.voiceId,
      fallId: payload.fallId,
    )) {
      return Handoff.unavailable;
    }
    if (started || stopped) return Handoff.unavailable;
    started = true;
    final rehearsal = D3Preview.pending;
    if (profileD3) D3Preview.pending = null;
    final numbers = <String>{};
    int? subscription;
    int? cooldownSeconds;
    var rechecked = false;
    for (final contact in payload.recipients) {
      final row = SmsOutcome(contact);
      outcomes.add(row);
      try {
        // A cooldown blocks this entire event even if it expires mid-loop.
        if (cooldownSeconds != null) {
          row.issue = 'cooldown';
          row.waitSeconds = cooldownSeconds;
          continue;
        }
        if (stopped) {
          row.issue = 'cancelled';
          continue;
        }
        final settings = await read().timeout(const Duration(seconds: 3));
        if (stopped) {
          row.issue = 'cancelled';
          continue;
        }
        if (settings.testMode || !settings.smsAuthorized) {
          row.issue = 'disabled';
          continue;
        }
        var status = await smsStatus(event: payload.id);
        if (!rechecked &&
            !submitted &&
            !stopped &&
            shouldRecheck(payload.trigger, status)) {
          rechecked = true;
          status = await recheckService(
            status,
            () => stopped,
            () => smsStatus(event: payload.id),
          );
        }
        if (stopped) {
          row.issue = 'cancelled';
          continue;
        }
        final wait = status['waitMs'] as int? ?? 0;
        if (wait > 0) {
          row.issue = 'cooldown';
          row.waitSeconds = cooldownSeconds = (wait / 1000).ceil();
          continue;
        }
        if (status['permission'] != 'granted') {
          row.issue = status['permission'] as String? ?? 'blocked';
          continue;
        }
        if (status['service'] != 'ready') {
          row.issue = status['service'] as String? ?? 'blocked';
          continue;
        }
        subscription ??= status['sub'] as int?;
        if (subscription == null ||
            subscription < 0 ||
            subscription != status['sub']) {
          row.issue = 'subscription';
          continue;
        }
        final latest = await read().timeout(const Duration(seconds: 3));
        if (stopped) {
          row.issue = 'cancelled';
          continue;
        }
        if (latest.testMode || !latest.smsAuthorized) {
          row.issue = 'disabled';
          continue;
        }
        final phone = TrustedContact.normalizePhone(contact.phone);
        if (phone == null ||
            !latest.recipients.any(
              (c) =>
                  c.id == contact.id &&
                  TrustedContact.normalizePhone(c.phone) == phone,
            ) ||
            !numbers.add(phone)) {
          row.issue = 'invalid';
          continue;
        }
        if (kDebugMode && locationTest) {
          if (subscription != expectedSub) {
            row.issue = 'subscription';
            continue;
          }
          if (latest.recipients.length != 1 || payload.recipients.length != 1) {
            row.issue = 'blocked';
            continue;
          }
        }
        if (!kDebugMode || locationTest || authorizeFix != null) {
          final checked = await authorizeFix
              ?.call(payload.location)
              .timeout(
                const Duration(milliseconds: 650),
                onTimeout: () =>
                    const LocationResult.missing(LocationIssue.unavailable),
              );
          if (stopped) {
            row.issue = 'cancelled';
            continue;
          }
          final fix =
              payload.location.source == 'GuardME' && !latest.saveLocation
              ? const LocationResult.missing(LocationIssue.unavailable)
              : checked ??
                    refreshFix?.call(payload.location) ??
                    payload.location;
          if (profileD3 &&
              (!latest.saveLocation ||
                  subscription != 1 ||
                  rehearsal?.matches(contact, fix) != true)) {
            row.issue = 'd3';
            continue;
          }
          // Freeze the event text before the first submission. Recheck access
          // for each destination without changing the age printed in the SMS.
          if (preparedBody == null) {
            preparedFix = fix;
            preparedBody =
                fix.position == payload.location.position &&
                    fix.cached == payload.location.cached
                ? payload.message
                : SosPayload(
                    id: payload.id,
                    trigger: payload.trigger,
                    created: payload.created,
                    recipients: payload.recipients,
                    location: fix,
                  ).message;
            if (kDebugMode) testBody = preparedBody;
          } else if (preparedFix?.position != null &&
              (fix.position != preparedFix?.position ||
                  (preparedFix?.source == 'GuardME' && !latest.saveLocation))) {
            row.issue = 'blocked';
            continue;
          }
        }
        if (payload.trigger == SosTrigger.impact) {
          final current = await read().timeout(const Duration(seconds: 3));
          if (current.testMode ||
              !current.smsAuthorized ||
              !current.recipients.any(
                (c) =>
                    c.id == contact.id &&
                    TrustedContact.normalizePhone(c.phone) == phone,
              ) ||
              interruptedFall.value == payload.fallId ||
              !await fallRequest('valid', payload.fallId)) {
            row.issue = 'cancelled';
            continue;
          }
        }
        update(SosState.submitting);
        if (stopped) {
          row.issue = 'cancelled';
          continue;
        }
        submitted = true;
        row.issue = 'unknown';
        final result = await smsChannel
            .invokeMapMethod<String, dynamic>('submit', {
              'event': payload.id,
              'source': payload.trigger.name,
              if (payload.trigger == SosTrigger.impact)
                'fallSessionId': payload.fallId,
              if (payload.trigger == SosTrigger.voice)
                'voiceSessionId': payload.voiceId,
              'shake': payload.trigger == SosTrigger.shake,
              'quickSettings': payload.trigger == SosTrigger.quickSettings,
              'homeScreenWidget':
                  payload.trigger == SosTrigger.homeScreenWidget,
              'recipient': contact.id,
              'slot': outcomes.length - 1,
              'phone': phone,
              'authorized': latest.smsAuthorized,
              'testMode': latest.testMode,
              'sub': subscription,
              'body': kDebugMode && !locationTest ? profileA : preparedBody!,
            })
            .timeout(const Duration(seconds: 5));
        if (result?['error'] != null) {
          row.issue = result!['error'] as String;
          if (result['exception'] != null) {
            row.reference =
                'Subscription $subscription · ${result["exception"]}';
          }
          if (row.issue == 'cooldown') {
            row.waitSeconds = cooldownSeconds =
                ((result['waitMs'] as int) / 1000).ceil();
          }
          continue;
        }
        final key = result?['key'] as String?;
        final length = result?['parts'] as int?;
        if (key == null || length == null || length < 1) continue;
        row.reference =
            'Subscription $subscription · ${result?["encoding"] ?? "encoding unknown"} · $length segment(s) · ${result?["units"] ?? "unknown"} units';
        row.key = key;
        row.parts = List.filled(length, 'waiting');
        row.issue = null;
      } catch (_) {
        row.issue ??= 'blocked';
      }
    }
    submitted = outcomes.any((r) => r.key != null || r.unknown);
    if (kDebugMode &&
        locationTest &&
        (profileD3 || submitted || outcomes.any((r) => r.issue == 'unarmed'))) {
      await restoreMode?.call();
    }
    if (outcomes.any((r) => r.pending)) update(SosState.awaiting);
    final timer = Stopwatch()..start();
    for (
      int i = 0;
      i < polls &&
          !closed &&
          timer.elapsed.inSeconds < 60 &&
          outcomes.any((r) => r.pending);
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 750));
      for (final row in outcomes.where((r) => r.pending)) {
        if (closed || timer.elapsed.inSeconds >= 60) break;
        try {
          final parts = await smsChannel
              .invokeListMethod<dynamic>('results', {'key': row.key})
              .timeout(const Duration(seconds: 2));
          if (parts == null || parts.length != row.parts.length) continue;
          for (int j = 0; j < parts.length; j++) {
            final entry = parts[j];
            if (entry is! Map || entry['index'] != j) continue;
            // A later poll for another segment cannot overwrite a final report.
            if (row.hasFinalReport(j)) continue;
            final p = entry['status'];
            if (row.parts[j] == 'waiting' &&
                    const {
                      'sent',
                      'delivered',
                      'failed',
                      'radio',
                      'service',
                    }.contains(p) ||
                row.parts[j] == 'sent' && p == 'delivered') {
              row.parts[j] = p as String;
            }
            if (row.parts[j] == p) row.callbacks[j] = entry;
          }
        } catch (_) {
          /* No evidence of transmission or failure. */
        }
      }
      if (outcomes.any((r) => r.pending)) update(SosState.awaiting);
    }
    for (final row in outcomes) {
      row.finished = true;
      row.parts = row.parts.map((p) => p == 'waiting' ? 'unknown' : p).toList();
    }
    return Handoff.completed;
  }

  SosState get result {
    if (outcomes.isEmpty) return SosState.failed;
    if (outcomes.every((r) => r.delivered)) return SosState.delivered;
    if (outcomes.every((r) => r.sent) &&
        outcomes.any((r) => r.deliveryFailed)) {
      return SosState.deliveryFailed;
    }
    if (outcomes.every((r) => r.sent)) return SosState.sent;
    if (outcomes.any((r) => r.sent || r.partial)) return SosState.partial;
    if (outcomes.any((r) => r.unknown)) return SosState.unknown;
    return SosState.failed;
  }
}
