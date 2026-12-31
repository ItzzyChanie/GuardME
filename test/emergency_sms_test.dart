import 'dart:async';
import 'dart:convert';
import 'package:guardme/services/link_free_sms.dart';
import 'package:guardme/services/history.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/services/safety_location.dart';
import 'package:guardme/services/safety_services.dart';
import 'package:guardme/services/sos_coordinator.dart';

class Missing extends SafetyLocation {
  @override
  Future<LocationResult> get() async =>
      const LocationResult.missing(LocationIssue.timeout);
}

class SyntheticFix extends SafetyLocation {
  @override
  Future<LocationResult> get() async => LocationResult.fix(
    Position(
      latitude: 0,
      longitude: 0,
      timestamp: DateTime.now().subtract(const Duration(seconds: 2)),
      accuracy: 14,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    ),
    false,
    Duration.zero,
    LocationAccuracyStatus.precise,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final a = TrustedContact(name: 'A', phone: '+12025550101');
  final b = TrustedContact(name: 'B', phone: '+12025550102');
  final live = SafetySettings(
    contacts: [a, b],
    testMode: false,
    smsAuthorized: true,
  );
  late SafetySettings settings;
  late AndroidSmsDispatcher sender;
  late Map<String, Object> status;
  late Map<String, List<String>> results;
  final calls = <MethodCall>[];
  final reports = <String, int>{};
  final pollsByKey = <String, int>{};
  bool throws = false;
  void Function()? after;
  SosPayload alert([List<TrustedContact>? contacts]) => SosPayload(
    id: 'AAAAAAAAAAAAAAAAAAAAAA==',
    trigger: SosTrigger.manual,
    created: DateTime.utc(2026, 12, 18),
    recipients: contacts ?? [a],
    location: const LocationResult.missing(LocationIssue.timeout),
  );
  test(
    'carrier guidance distinguishes unconfirmed sends, service and delivery',
    () {
      final row = SmsOutcome(a)
        ..parts = ['unknown']
        ..finished = true;
      expect(row.detail, loadGuidance);
      row.parts = ['failed'];
      row.callbacks[0] = {
        'sent': {'code': 1},
      };
      expect(row.detail, loadGuidance);
      row.callbacks.clear();
      for (final reason in ['radio', 'service']) {
        row.parts = [reason];
        expect(row.detail, signalGuidance);
      }
      row.parts = ['sent'];
      expect(row.detail, 'Sent. Delivery unconfirmed.');
    },
  );

  test('recipient snapshots isolate partial, late and duplicate reports', () {
    final first = SmsOutcome(a)
      ..parts = ['sent']
      ..finished = true;
    final other = SmsOutcome(b)
      ..issue = 'unknown'
      ..finished = true;
    final payload = alert([a, b]);
    final result = SosDispatchResult(payload, [first, other]);
    expect(result.confirmedCount, 1);
    expect(result.unconfirmedCount, 1);
    expect(result.perRecipientResults.last.unknown, isTrue);
    expect(result.perRecipientResults.clear, throwsUnsupportedError);
    expect(result.failureReasons.clear, throwsUnsupportedError);
    final late = RecipientStatus('submitted', {'sent': -1, 'delivery': 0});
    expect(other.reconcile(late), isTrue);
    expect(other.reconcile(late), isFalse);
    final updated = SosDispatchResult(payload, [first, other]);
    expect(updated.confirmedCount, 2);
    expect(updated.perRecipientResults.last.delivered, isTrue);
    expect(result.confirmedCount, 1);
    expect(result.failureReasons.containsKey(b.id), isTrue);
  });
  test('pending and modem failure stay distinct', () {
    final pending = SmsOutcome(a)
      ..key = 'key'
      ..parts = ['waiting'];
    final failed = SmsOutcome(b)
      ..parts = ['failed']
      ..callbacks[0] = {
        'sent': {'code': 16},
      };
    final result = SosDispatchResult(alert([a, b]), [pending, failed]);
    expect(result.confirmedCount, 0);
    expect(result.perRecipientResults.first.pending, isTrue);
    expect(result.perRecipientResults.last.modemError, isTrue);
  });

  setUp(() {
    settings = live;
    calls.clear();
    reports.clear();
    pollsByKey.clear();
    throws = false;
    after = null;
    sender = AndroidSmsDispatcher(() async => settings, (_) {}, polls: 1);
    status = {'permission': 'granted', 'service': 'ready', 'sub': 2};
    results = {
      a.id: ['sent'],
      b.id: ['delivered'],
    };
    platform.setMockMethodCallHandler(smsChannel, (call) async {
      if (call.method == 'check') return status;
      if (call.method == 'results') {
        final key = call.arguments['key'] as String;
        pollsByKey[key] = 1 + (pollsByKey[key] ?? 0);
        final states = results[call.arguments['key']]!;
        return [
          for (final (i, state) in states.indexed)
            {
              'status': state,
              if (reports.containsKey(key))
                'delivery': {
                  'tpStatus': reports[key],
                  'name': 'RESULT_OK',
                  'code': -1,
                  'elapsed': 120,
                  'timestamp': 2000,
                },
              'index': i,
              if (state != 'waiting')
                'sent': {
                  'timestamp': 1000,
                  'elapsed': 5,
                  'code': state == 'failed' ? 1 : -1,
                  'name': state == 'failed'
                      ? 'RESULT_ERROR_GENERIC_FAILURE'
                      : 'RESULT_OK',
                  if (state == 'failed') 'errorCode': 42,
                },
            },
        ];
      }
      if (call.method != 'submit') throw StateError('Unexpected method');
      calls.add(call);
      if (throws) throw PlatformException(code: 'interrupted');
      after?.call();
      final key = call.arguments['recipient'];
      return {'key': key, 'parts': results[key]!.length};
    });
  });
  for (final source in [SosTrigger.voice, SosTrigger.impact]) {
    final impact = source == SosTrigger.impact;
    for (final scenario in [
      'allowed',
      'missing session',
      'revoked',
      'permission',
      'recipient',
      'test',
      'cooldown',
      if (impact) 'stale ticket',
    ]) {
      test('$source SMS boundary $scenario', () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              fallChannel,
              (call) async =>
                  call.method == 'valid' &&
                  call.arguments == 7 &&
                  scenario != 'stale ticket',
            );
        final payload = SosPayload(
          id: alert().id,
          trigger: source,
          voiceId: impact || scenario == 'missing session' ? null : 7,
          fallId: !impact || scenario.contains('session') ? null : 7,
          created: alert().created,
          recipients: [a, b],
          location: alert().location,
        );
        if (scenario == 'revoked') {
          after = () => settings = live.configure(smsAuthorized: false);
        }
        if (scenario == 'permission') status['permission'] = 'denied';
        if (scenario == 'recipient') {
          settings = SafetySettings(testMode: false, smsAuthorized: true);
        }
        if (scenario == 'test') settings = live.configure(testMode: true);
        if (scenario == 'cooldown') status['waitMs'] = 500;
        await sender.dispatch(payload);
        await sender.dispatch(payload);
        expect(
          calls.map((c) => c.arguments['recipient']),
          scenario == 'allowed'
              ? [a.id, b.id]
              : scenario == 'revoked'
              ? [a.id]
              : [],
        );
        for (final call in calls) {
          expect(
            call.arguments[impact ? 'fallSessionId' : 'voiceSessionId'],
            7,
          );
          expect(call.arguments['testMode'], false);
          expect(call.arguments['authorized'], true);
        }
        if (scenario == 'allowed') expect(sender.outcomes.last.delivered, true);
      });
    }
  }
  test(
    'bounded check only for authorized shake radio failures without cooldown',
    () {
      for (final service in ['radio', 'service']) {
        final offline = {...status, 'service': service};
        expect(shouldRecheck(SosTrigger.shake, offline), isTrue);
        expect(shouldRecheck(SosTrigger.manual, offline), isFalse);
        expect(
          shouldRecheck(SosTrigger.shake, {...offline, 'waitMs': 1}),
          isFalse,
        );
        expect(
          shouldRecheck(SosTrigger.shake, {...offline, 'permission': 'denied'}),
          isFalse,
        );
      }
      expect(shouldRecheck(SosTrigger.shake, status), isFalse);
      expect(shouldRecheck(SosTrigger.shake, {}), isFalse);
    },
  );
  testWidgets(
    'recheck respects cancellation, time limit, SIM changes and recovery',
    (t) async {
      final initial = {...status, 'service': 'radio'};
      var count = 0;
      Future<Map<String, dynamic>> check() async {
        count++;
        return status;
      }

      final cancelled = recheckService(initial, () => true, check);
      final recovered = recheckService(initial, () => false, check);
      final changed = recheckService(
        initial,
        () => false,
        () async => {...status, 'sub': 3},
      );
      final timeout = recheckService(
        initial,
        () => false,
        () => Completer<Map<String, dynamic>>().future,
      );
      await t.pump(const Duration(milliseconds: 250));
      expect(await cancelled, initial);
      expect(await recovered, status);
      expect((await changed)['service'], 'subscription');
      expect(count, 1);
      await t.pump(const Duration(milliseconds: 500));
      expect(await timeout, initial);
      expect(calls, isEmpty);
    },
  );
  tearDown(() => platform.setMockMethodCallHandler(smsChannel, null));
  testWidgets(
    'late Android result updates open SOS and Home once without retry',
    (tester) async {
      settings = live.remove(b.id);
      results[a.id] = ['waiting'];
      platform.setMockMethodCallHandler(
        History.channel,
        (call) async => call.method == 'load' ? <String>[] : null,
      );
      addTearDown(
        () => platform.setMockMethodCallHandler(History.channel, null),
      );
      final history = History.instance;
      await tester.pump();
      final sos = SosCoordinator(
        contacts: settings.recipients,
        readSettings: () async => settings,
        expectedSub: 2,
        testMode: false,
        authorized: true,
        location: SyntheticFix(),
      )..start();
      addTearDown(sos.dispose);
      await tester.pump(const Duration(seconds: 3));
      for (int i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 750));
      }
      expect(sos.state, SosState.unknown);
      Future<void> report(int code) async {
        final json = jsonEncode({
          'id': sos.id,
          'test': false,
          'method': 'manual',
          'active': false,
          'created': sos.created.millisecondsSinceEpoch,
          'state': 'unknown',
          'issues': ['submitted'],
          'receipts': {
            '0': {'sent': code},
          },
        });
        await platform.handlePlatformMessage(
          History.channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('changed', json),
          ),
          (_) {},
        );
        await tester.pump();
      }

      await report(-1);
      await report(-1);
      expect(sos.state, SosState.sent);
      expect(history.sent, 1);
      expect(calls, hasLength(1));
    },
  );
  for (final trigger in [
    SosTrigger.manual,
    SosTrigger.shake,
    SosTrigger.quickSettings,
    SosTrigger.homeScreenWidget,
  ]) {
    testWidgets(
      '$trigger one selected contact completes one simulated handoff',
      (tester) async {
        final one = live.remove(b.id).configure(testMode: true);
        final sos = SosCoordinator(
          trigger: trigger,
          contacts: one.recipients,
          readSettings: () async => one,
          testMode: true,
          authorized: true,
          location: Missing(),
        )..start();
        sos.start();
        await tester.pump(const Duration(seconds: 3));
        expect(sos.state, SosState.simulated);
        expect(sos.payload!.trigger, trigger);
        expect(sos.payload!.recipients.single.id, a.id);
        expect(calls, isEmpty);
        sos.dispose();
      },
    );
  }

  testWidgets(
    'single submission stops polling after six seconds, late modem error is final',
    (tester) async {
      settings = live.remove(b.id);
      sender = AndroidSmsDispatcher(() async => settings, (_) {});
      results[a.id] = ['waiting'];
      final task = sender.dispatch(alert());
      await tester.pump();
      for (int i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 750));
      }
      expect(sender.outcomes.single.finished, isTrue);
      await task;
      expect(sender.result, SosState.unknown);
      final row = sender.outcomes.single;
      expect(row.reconcile(RecipientStatus('submitted', {'sent': 16})), isTrue);
      expect(row.detail, contains('Modem error'));
      expect(row.diagnostics, contains('Late Android result 16'));
      expect(sender.result, SosState.failed);
      expect(
        row.reconcile(RecipientStatus('submitted', {'sent': -1})),
        isFalse,
      );
      expect(calls.single.arguments['slot'], 0);
      expect(calls.single.arguments['recipient'], a.id);
    },
  );

  test(
    'late send and delivery are distinct and can resolve an unknown result',
    () {
      final row = SmsOutcome(a)
        ..key = 'test'
        ..parts = ['unknown']
        ..finished = true;
      expect(
        row.reconcile(RecipientStatus('submitted', {'delivery': 0})),
        isFalse,
      );
      expect(row.sent, isFalse);
      expect(row.reconcile(RecipientStatus('submitted', {'sent': -1})), isTrue);
      expect(row.sent, isTrue);
      expect(row.delivered, isFalse);
      expect(
        row.reconcile(
          RecipientStatus('submitted', {'sent': -1, 'delivery': 0}),
        ),
        isTrue,
      );
      expect(row.delivered, isTrue);
      expect(
        row.reconcile(
          RecipientStatus('submitted', {'sent': -1, 'delivery': 68}),
        ),
        isFalse,
      );
    },
  );
  for (final mode in ['simulation', 'disabled', 'live']) {
    testWidgets('coordinator $mode and fresh restart', (tester) async {
      settings = live
          .remove(b.id)
          .configure(
            testMode: mode == 'simulation',
            smsAuthorized: mode != 'disabled',
          );
      var restored = false;
      SosCoordinator create() => SosCoordinator(
        contacts: settings.recipients,
        readSettings: () async => settings,
        location: SyntheticFix(),
        expectedSub: 2,
        restoreMode: () async {
          restored = true;
        },
        testMode: settings.testMode,
        authorized: settings.smsAuthorized,
      );
      results[a.id] = ['delivered'];
      final sos = create()..start();
      sos.start();
      await tester.pump(const Duration(seconds: 3));
      if (mode == 'live') {
        expect(sos.state, SosState.awaiting);
        expect(restored, isTrue);
        expect(calls.single.arguments['body'], contains('Fresh'));
        expect(
          calls.single.arguments['body'],
          contains('Fresh fix: 14m accuracy.'),
        );
        expect(
          calls.single.arguments['body'],
          contains('GPS: Latitude: 0.000000, Longitude: 0.000000'),
        );
        expect(calls.single.arguments['body'], isNot(contains('http')));
        sos.cancel();
        await tester.pump(const Duration(seconds: 1));
        expect(sos.state, SosState.delivered);
      } else {
        expect(
          sos.state,
          mode == 'simulation' ? SosState.simulated : SosState.disabled,
        );
      }
      sos.dispose();
      final restarted = create();
      await tester.pump(const Duration(seconds: 10));
      expect(restarted.state, SosState.idle);
      expect(calls.length, mode == 'live' ? 1 : 0);
      restarted.dispose();
    });
  }
  test(
    'legacy visual preview cannot authorize SMS and secure consent survives edits',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        'safety_settings_v1': '{"contacts":[],"testMode":false,"sms":true}',
      });
      const storage = SafetyStorage();
      expect(const SafetySettings().smsAuthorized, isFalse);
      final old = await storage.read();
      expect(old.smsAuthorized, isFalse);
      await storage.write(
        old.configure(smsAuthorized: true).upsert(a).upsert(b).remove(b.id),
      );
      final saved = await storage.read();
      expect(saved.smsAuthorized, isTrue);
      expect(saved.recipients.single.id, a.id);
      expect(calls, isEmpty);
    },
  );
  for (final problem in [
    'unrequested',
    'denied',
    'restricted',
    'unsupported',
    'subscription',
    'radio',
    'sim',
  ]) {
    test('blocks $problem', () async {
      status[['unrequested', 'denied', 'restricted'].contains(problem)
              ? 'permission'
              : 'service'] =
          problem;
      await sender.dispatch(alert());
      expect(calls, isEmpty);
      expect(sender.outcomes.single.issue, problem);
    });
  }
  for (final value in [
    live.configure(testMode: true),
    live.configure(smsAuthorized: false),
    live.remove(a.id),
    live.upsert(
      TrustedContact(id: a.id, name: 'A', phone: a.phone, selected: false),
    ),
  ]) {
    test(
      'settings gate ${value.testMode} ${value.smsAuthorized} ${value.contacts.length}',
      () async {
        settings = value;
        await sender.dispatch(alert());
        expect(calls, isEmpty);
      },
    );
  }
  test('debug test handoff and no re-entry', () async {
    await sender.dispatch(alert([a, a]));
    expect(await sender.dispatch(alert()), Handoff.unavailable);
    final args = calls.single.arguments;
    expect(
      args['body'],
      equals('GUARDME TEST - NO EMERGENCY. Basic SMS test.'),
    );
    expect(args['body'], isNot(contains('https')));
    expect(
      emergencyMessage(alert().created, null),
      contains('Location unavailable'),
    );
    expect(
      emergencyMessage(alert().created, null),
      contains(smsTimestamp(alert().created)),
    );
    expect(args['body'], isNot(contains('Need help')));
    expect(args['phone'], a.phone);
    expect(args['sub'], 2);
    expect(sender.outcomes.first.sent, isTrue);
    expect(sender.outcomes.first.delivered, isFalse);
  });
  testWidgets(
    'repeated and contradictory segment callbacks cannot replace confirmed results',
    (tester) async {
      results[a.id] = ['delivered', 'waiting'];
      sender = AndroidSmsDispatcher(() async => settings, (_) {}, polls: 3);
      final future = sender.dispatch(alert());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      await tester.pump(const Duration(milliseconds: 750));
      results[a.id] = ['failed', 'sent'];
      await tester.pump(const Duration(milliseconds: 750));
      await future;
      expect(sender.outcomes.single.parts, ['delivered', 'sent']);
      expect(sender.result, SosState.sent);
      expect(calls.length, 1);
    },
  );
  test(
    'one event freezes the prepared location age while rechecking access',
    () async {
      final p = (await SyntheticFix().get()).position!;
      var checks = 0;
      LocationResult cached(int age) => LocationResult.fix(
        p,
        true,
        Duration(seconds: age),
        LocationAccuracyStatus.precise,
      );
      final event = SosPayload(
        id: alert().id,
        trigger: SosTrigger.manual,
        created: alert().created,
        recipients: [a, b],
        location: cached(90),
      );
      final bodies = <String?>[];
      sender = AndroidSmsDispatcher(
        () async => settings,
        (state) {
          if (state == SosState.submitting) bodies.add(sender.preparedBody);
        },
        polls: 1,
        authorizeFix: (_) async => cached(90 + checks++),
      );
      results[a.id] = ['failed'];
      await sender.dispatch(event);
      await sender.dispatch(event);
      expect(checks, 2);
      expect(bodies, [event.message, event.message]);
      expect(calls.map((c) => c.arguments['event']), [event.id, event.id]);
      expect(calls.map((c) => c.arguments['recipient']), [a.id, b.id]);
      expect(sender.outcomes.last.delivered, isTrue);
      expect(sender.outcomes.last.diagnostics, isNot(contains(event.id)));
    },
  );
  test(
    'a revoked position cannot be reused for the second submission',
    () async {
      final fix = await SyntheticFix().get();
      sender = AndroidSmsDispatcher(
        () async => settings,
        (_) {},
        polls: 0,
        authorizeFix: (_) async => calls.isEmpty
            ? fix
            : const LocationResult.missing(LocationIssue.permission),
      );
      await sender.dispatch(
        SosPayload(
          id: alert().id,
          trigger: SosTrigger.manual,
          created: alert().created,
          recipients: [a, b],
          location: fix,
        ),
      );
      expect(calls.length, 1);
      expect(sender.outcomes.last.issue, 'blocked');
    },
  );
  test('multipart independent outcomes', () async {
    results[a.id] = ['failed', 'sent'];
    results[b.id] = ['delivered', 'delivered'];
    await sender.dispatch(alert([a, b]));
    expect(sender.result, SosState.partial);
    expect(sender.outcomes.first.partial, isTrue);
    expect(sender.outcomes.last.delivered, isTrue);
    expect(calls.length, 2);
  });
  test('missing callback stays unknown', () async {
    results[a.id] = ['waiting'];
    await sender.dispatch(alert());
    expect(sender.result, SosState.unknown);
    expect(calls.length, 1);
  });
  testWidgets(
    'TP 68 ends polling immediately while preserving the successful send and sibling delivery',
    (tester) async {
      sender = AndroidSmsDispatcher(() async => settings, (_) {});
      reports[a.id] = 68;
      reports[b.id] = 0;
      final task = sender.dispatch(alert([a, b]));
      await tester.pump();
      expect(sender.outcomes.first.detail, contains('Submitted'));
      await tester.pump(const Duration(milliseconds: 750));
      expect(sender.outcomes.every((r) => r.finished), isTrue);
      await task;
      expect(sender.result, SosState.deliveryFailed);
      expect(sender.outcomes.every((r) => r.sent), isTrue);
      expect(
        sender.outcomes.first.detail,
        contains('Permanent delivery failure'),
      );
      expect(sender.outcomes.first.diagnostics, contains('TP-Status 68'));
      expect(sender.outcomes.last.delivered, isTrue);
      expect(pollsByKey, {a.id: 1, b.id: 1});
      expect(calls.length, 2);
    },
  );
  testWidgets('temporary report remains pending for carrier update only', (
    tester,
  ) async {
    sender = AndroidSmsDispatcher(() async => settings, (_) {});
    reports[a.id] = 36;
    results[b.id] = ['sent'];
    reports[b.id] = 100;
    final task = sender.dispatch(alert([a, b]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    expect(sender.outcomes.first.pending, isTrue);
    expect(sender.outcomes.first.detail, contains('still trying'));
    expect(sender.outcomes.last.pending, isFalse);
    expect(sender.outcomes.last.detail, contains('stopped trying'));
    reports[a.id] = 0;
    results[a.id] = ['delivered'];
    await tester.pump(const Duration(milliseconds: 750));
    expect(sender.outcomes.first.delivered, isTrue);
    await task;
    expect(pollsByKey, {a.id: 2, b.id: 1});
    expect(calls.length, 2);
  });
  test(
    'submission, transmission and absent or nonconfirming reports remain distinct',
    () {
      final row = SmsOutcome(a)
        ..key = 'key'
        ..parts = ['sent'];
      expect(row.detail, contains('Delivery pending'));
      row.finished = true;
      expect(row.detail, contains('Delivery unconfirmed'));
      row.finished = false;
      for (final code in [1, 2, 31, 32, 63, 64, 95, 96, 127, 128, 255]) {
        row.callbacks[0] = {
          'delivery': {'tpStatus': code},
        };
        expect(row.pending, (code >= 32 && code <= 63) || code >= 128);
        expect(row.deliveryFailed, code >= 64 && code < 128);
        expect(row.delivered, isFalse);
      }
      row.parts = ['failed'];
      expect(row.sent, isFalse);
      expect(row.detail, contains('Transmission failed'));
      row.issue = 'blocked';
      expect(row.detail, contains('Submission blocked'));
    },
  );
  test('channel interruption cannot trigger retry', () async {
    throws = true;
    await sender.dispatch(alert());
    expect(sender.result, SosState.unknown);
    expect(calls.length, 1);
  });
  for (final change in ['cancel', 'subscription', 'revoke', 'delete', 'mode']) {
    test('preserves first submission after $change', () async {
      after = () {
        switch (change) {
          case 'cancel':
            sender.stopped = true;
          case 'subscription':
            status['sub'] = 3;
          case 'revoke':
            status['permission'] = 'restricted';
          case 'delete':
            settings = live.remove(b.id);
          case 'mode':
            settings = live.configure(testMode: true);
        }
      };
      await sender.dispatch(alert([a, b]));
      expect(calls.length, 1);
      expect(sender.result, SosState.partial);
      expect(sender.outcomes.first.sent, isTrue);
    });
  }

  test('compact GSM alphabet, accuracy and cached warning', () {
    final t = DateTime.utc(2026, 12, 18);
    final p = Position(
      latitude: 0,
      longitude: 0,
      timestamp: t,
      accuracy: 14,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
    final short = emergencyMessage(t, p);
    expect(short.length, lessThanOrEqualTo(155));
    expect(short, startsWith(emergencyOpening));
    expect(short, contains('14m'));
    final cached = emergencyMessage(
      t,
      p,
      cachedAge: const Duration(seconds: 140),
      approximate: true,
    );
    expect(
      cached,
      matches(
        RegExp(r'Last known:? 140s ago\. Approx\. (?:Acc(?:uracy)?: )?14m\.'),
      ),
    );
    expect(cached, endsWith(smsTimestamp(t)));
    for (final body in [
      short,
      cached,
      for (final profile in SmsProfile.values)
        diagnosticBody(profile, location: p),
    ]) {
      expect(body, matches(RegExp(r'^[A-Za-z0-9 !.,:/?=+\n-]+$')));
    }
    expect(
      diagnosticBody(SmsProfile.location, location: p),
      contains(coordinates(p)),
    );
    expect(() => diagnosticBody(SmsProfile.location), throwsStateError);
    expect(diagnosticBody(SmsProfile.multipart).length, greaterThan(160));
  });
  testWidgets(
    'failed callback preserves code and missing callback remains unknown',
    (tester) async {
      results[a.id] = ['sent', 'waiting', 'failed'];
      final future = sender.dispatch(alert());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await future;
      final row = sender.outcomes.single;
      expect(row.parts, ['sent', 'unknown', 'failed']);
      expect(
        row.diagnostics,
        contains('RESULT_ERROR_GENERIC_FAILURE (1) radio 42'),
      );
      expect(row.diagnostics, contains('No callback observed'));
      expect(row.diagnostics, isNot(contains(a.phone)));
      expect(row.diagnostics, isNot(contains(profileA)));
      expect(calls.length, 1);
    },
  );
  testWidgets('profile D blocks multiple contacts before submission', (
    tester,
  ) async {
    final sos = SosCoordinator(
      contacts: live.recipients,
      readSettings: () async => live,
      location: Missing(),
      testMode: false,
      authorized: true,
    )..start();
    await tester.pump(const Duration(seconds: 3));
    expect(sos.state, SosState.singleRequired);
    expect(calls, isEmpty);
    sos.dispose();
  });

  for (final sub in [2, 3]) {
    testWidgets(
      'Profile D ${sub == 2 ? "uses location unavailable fallback" : "blocks changed subscription"}',
      (tester) async {
        settings = live.remove(b.id);
        results[a.id] = ['delivered'];
        final sos = SosCoordinator(
          contacts: settings.recipients,
          readSettings: () async => settings,
          location: sub == 2 ? Missing() : SyntheticFix(),
          expectedSub: sub,
          testMode: false,
          authorized: true,
        )..start();
        await tester.pump(const Duration(seconds: 3));
        if (sub == 2) {
          final body = calls.single.arguments['body'] as String;
          expect(
            body,
            startsWith(
              'GUARDME TEST - NO EMERGENCY.\nGPS: Location unavailable.',
            ),
          );
          expect(body, isNot(contains('Latitude')));
          expect(sos.totalMs, isNull);
          await tester.pump(const Duration(seconds: 1));
          expect(sos.state, SosState.delivered);
          expect(sos.locationMs, isNotNull);
          expect(sos.totalMs, greaterThanOrEqualTo(sos.submissionMs!));
          expect(sos.submissionMs, greaterThanOrEqualTo(sos.countdownMs!));
        } else {
          expect(calls, isEmpty);
          expect(sos.sms.outcomes.single.issue, 'subscription');
        }
        sos.dispose();
      },
    );
  }
  test('Profile D worst case cached fix keeps accuracy and coordinates', () {
    final fix = LocationResult.fix(
      Position(
        latitude: -89.99999,
        longitude: -179.99999,
        timestamp: DateTime.utc(2026),
        accuracy: 5000,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      ),
      true,
      const Duration(seconds: 300),
      LocationAccuracyStatus.reduced,
    );
    final body = profileD(fix, DateTime.utc(2026, 12, 31, 15, 59));
    expect(body, contains('Last known: 300s ago. Approx. Accuracy: 5000m.'));
    expect(body, contains('Latitude: -89.999990, Longitude: -179.999990'));
    expect(body.length, lessThanOrEqualTo(155));
  });

  test(
    'all selected recipients share one event and each receive one handoff',
    () async {
      final extra = List.generate(
        3,
        (i) => TrustedContact(
          name: 'Extra $i',
          phone: '+1202555011$i',
          selected: i != 2,
        ),
      );
      for (final contact in extra) {
        settings = settings.upsert(contact);
        results[contact.id] = ['delivered'];
      }
      final payload = alert(settings.recipients);
      await sender.dispatch(payload);
      await sender.dispatch(payload);
      expect(calls, hasLength(4));
      expect(
        calls.map((c) => c.arguments['recipient']),
        unorderedEquals([a.id, b.id, extra.first.id, extra[1].id]),
      );
      expect(calls.every((c) => c.arguments['event'] == payload.id), isTrue);
    },
  );

  test('a cooldown cannot expire midway through the same event', () async {
    var reads = 0;
    final blocked = AndroidSmsDispatcher(
      () async {
        status['waitMs'] = ++reads == 1 ? 1 : 0;
        return settings;
      },
      (_) {},
      polls: 0,
    );
    await blocked.dispatch(alert(settings.recipients));
    expect(blocked.outcomes.map((row) => row.issue), ['cooldown', 'cooldown']);
    expect(calls, isEmpty);
  });

  testWidgets('gap blocks a new SOS without scheduling a delayed retry', (
    tester,
  ) async {
    status['waitMs'] = 29999;
    await sender.dispatch(alert());
    expect(sender.outcomes.single.issue, 'cooldown');
    expect(sender.outcomes.single.waitSeconds, 30);
    expect(sender.submitted, isFalse);
    status['waitMs'] = 0;
    await tester.pump(const Duration(seconds: 31));
    expect(calls, isEmpty);
    expect(await sender.dispatch(alert()), Handoff.unavailable);
    expect(calls, isEmpty);
    final next = AndroidSmsDispatcher(() async => settings, (_) {}, polls: 0);
    await next.dispatch(
      SosPayload(
        id: 'BBBBBBBBBBBBBBBBBBBBBB==',
        trigger: SosTrigger.manual,
        created: DateTime.utc(2026),
        recipients: [a],
        location: const LocationResult.missing(LocationIssue.timeout),
      ),
    );
    expect(calls.length, 1);
  });
  testWidgets(
    'simulation then an explicitly enabled new event receives one native handoff',
    (tester) async {
      settings = live.remove(b.id).configure(testMode: true);
      SosCoordinator create() => SosCoordinator(
        contacts: settings.recipients,
        readSettings: () async => settings,
        location: SyntheticFix(),
        expectedSub: 2,
        testMode: settings.testMode,
        authorized: true,
        restoreMode: () async {
          settings = settings.configure(testMode: true);
        },
      );
      final practice = create()..start();
      await tester.pump(const Duration(seconds: 3));
      expect(practice.state, SosState.simulated);
      expect(calls, isEmpty);
      practice.dispose();
      settings = settings.configure(testMode: false);
      results[a.id] = ['delivered'];
      bool? modeAtSubmission;
      after = () => modeAtSubmission = settings.testMode;
      final active = create()..start();
      await tester.pump(const Duration(seconds: 3));
      expect(calls.length, 1);
      expect(modeAtSubmission, isFalse);
      expect(settings.testMode, isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(active.state, SosState.delivered);
      active.dispose();
    },
  );
}
