import 'package:guardme/services/link_free_sms.dart';
import 'dart:async';
import 'package:guardme/services/history.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:guardme/services/safety_location.dart';
import 'package:guardme/services/safety_services.dart';
import 'package:guardme/services/sos_coordinator.dart';
import 'package:guardme/features/sos/sos_sheet.dart';

final time = DateTime.utc(2026, 12, 17, 3, 4, 5);
Position point(int seconds, {double error = 80, bool mock = false}) => Position(
  // Synthetic origin, never a recorded device position.
  latitude: 0,
  longitude: 0,
  timestamp: time.subtract(Duration(seconds: seconds)),
  accuracy: error,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
  isMocked: mock,
);

class FakeProvider extends LocationProvider {
  final controller = StreamController<Position>();
  LocationPermission access = LocationPermission.whileInUse;
  bool on = true;
  Position? cache;
  LocationAccuracyStatus level = LocationAccuracyStatus.precise;
  @override
  Future<bool> enabled() async => on;
  @override
  Future<LocationPermission> permission() async => access;
  @override
  Future<LocationAccuracyStatus> precision() async => level;
  @override
  Future<Position?> last() async => cache;
  @override
  Stream<Position> positions() => controller.stream;
}

class Capture implements SosDispatcher {
  final calls = <SosPayload>[];
  bool fail = false;
  @override
  Future<Handoff> dispatch(SosPayload alert) async {
    calls.add(alert);
    if (fail) throw StateError('simulation failed');
    return const SimulationDispatcher().dispatch(alert);
  }
}

// Widget tests have no device rasterizer. Release the first frame explicitly.
class _SosBinding extends AutomatedTestWidgetsFlutterBinding {
  Completer<void>? raster;
  @override
  Future<void> get waitUntilFirstFrameRasterized =>
      raster?.future ?? super.waitUntilFirstFrameRasterized;
}

void main() {
  final binding = _SosBinding();
  late FakeProvider provider;
  late Capture capture;
  late SafetySettings saved;
  late TrustedContact first, second;
  const countdown = Duration(seconds: 3);
  const budget = Duration(seconds: 6);
  setUp(() {
    provider = FakeProvider();
    capture = Capture();
    first = TrustedContact(name: 'A', phone: '+12025550103');
    second = TrustedContact(name: 'B', phone: '+12025550100');
    saved = SafetySettings(contacts: [first, second]);
  });
  for (final mode in [true, false]) {
    testWidgets(
      'voice simulation rechecks Test Mode $mode and excludes alerts',
      (t) async {
        provider.on = false;
        final records = <EmergencyEvent>[];
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          History.channel,
          (call) async {
            if (call.method == 'record') {
              records.add(EmergencyEvent(call.arguments));
            }
            return null;
          },
        );
        final sos = SosCoordinator(
          trigger: SosTrigger.voice,
          contacts: saved.recipients,
          authorized: true,
          readSettings: () async =>
              saved.configure(testMode: mode, smsAuthorized: true),
          location: SafetyLocation(provider: provider, now: () => time),
        );
        addTearDown(sos.dispose);
        sos.start();
        sos.start();
        await t.pump(countdown);
        await t.pump(budget);
        expect(sos.state, mode ? SosState.simulated : SosState.cancelled);
        expect(sos.sms.started, false);
        expect(records.map((e) => e.id).toSet(), hasLength(1));
        expect(records.last.method, 'Voice Detection');
        expect(records.last.status, mode ? 'Simulation complete' : 'Cancelled');
        expect(records.every((e) => e.test && !e.counted), true);
        expect(supportsLiveTrigger(SosTrigger.voice), false);
      },
    );
  }
  for (final source in [SosTrigger.voice, SosTrigger.impact]) {
    final impact = source == SosTrigger.impact;
    for (final scenario in [
      'cancel',
      'mode changed',
      'no consent',
      'no session',
      'authorized',
      if (impact) 'stale ticket',
    ]) {
      testWidgets('live $source countdown $scenario', (t) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              fallChannel,
              (call) async =>
                  call.method == 'valid' &&
                  call.arguments == 7 &&
                  scenario != 'stale ticket',
            );
        provider.on = false;
        final submits = <MethodCall>[];
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(smsChannel, (
          call,
        ) async {
          if (call.method == 'check') {
            return {'permission': 'granted', 'service': 'ready', 'sub': 2};
          }
          if (call.method == 'submit') {
            submits.add(call);
            return {'key': 'mock', 'parts': 1};
          }
          return [
            {
              'index': 0,
              'status': 'sent',
              'sent': {'code': -1, 'timestamp': 1000},
            },
          ];
        });
        final live = SafetySettings(
          contacts: [first],
          testMode: scenario == 'mode changed',
          smsAuthorized: scenario != 'no consent',
        );
        final sos = SosCoordinator(
          trigger: source,
          voiceId: impact || scenario == 'no session' ? null : 7,
          fallId: !impact || scenario.contains('session') ? null : 7,
          testMode: false,
          authorized: true,
          expectedSub: 2,
          contacts: live.recipients,
          readSettings: () async => live,
          location: SafetyLocation(provider: provider, now: () => time),
        );
        addTearDown(sos.dispose);
        sos.start();
        sos.start();
        await t.pump(const Duration(seconds: 2));
        expect(submits, isEmpty);
        if (scenario == 'cancel') sos.cancel();
        await t.pump(const Duration(seconds: 1));
        await t.pump(budget);
        expect(submits, hasLength(scenario == 'authorized' ? 1 : 0));
        if (submits.isNotEmpty) {
          expect(
            submits.single.arguments[impact
                ? 'fallSessionId'
                : 'voiceSessionId'],
            7,
          );
        }
      });
    }
  }
  SosCoordinator event({Future<SafetySettings> Function()? read}) {
    final location = SafetyLocation(provider: provider, now: () => time);
    final sos = SosCoordinator(
      contacts: saved.recipients,
      readSettings: read ?? () async => saved,
      location: location,
      dispatcher: capture,
    );
    addTearDown(sos.dispose);
    return sos;
  }

  for (final trigger in [
    SosTrigger.quickSettings,
    SosTrigger.homeScreenWidget,
  ]) {
    for (final allow in [true, false]) {
      testWidgets(
        '$trigger protects details and respects visibility gate $allow',
        (tester) async {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          final calls = <String>[];
          final raster = binding.raster = Completer<void>();
          addTearDown(() => binding.raster = null);
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            tileChannel,
            (call) async {
              calls.add(call.method);
              return call.method == 'begin' ? allow : null;
            },
          );
          var reads = 0;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SosSheet(
                  trigger: trigger,
                  contacts: saved.recipients,
                  testMode: true,
                  readSettings: () async {
                    reads++;
                    return saved;
                  },
                  location: SafetyLocation(provider: provider),
                  manageContacts: () => fail('restricted route'),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(find.text('3'), findsOneWidget);
          expect(find.text('Cancel SOS'), findsOneWidget);
          expect(
            tester.getBottomLeft(find.text('3')).dy,
            lessThan(tester.getTopLeft(find.text('Cancel SOS')).dy),
          );
          expect(find.textContaining(first.phone), findsNothing);
          expect(find.text(first.name), findsNothing);
          expect(find.textContaining('Settings'), findsNothing);
          await tester.pump(countdown);
          expect(calls, isEmpty);
          raster.complete();
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(calls.where((m) => m == 'begin'), hasLength(1));
          if (allow) {
            expect(find.text('2'), findsOneWidget);
            await tester.tap(find.text('Cancel SOS'));
          }
          await tester.pump(countdown);
          expect(reads, 0);
          expect(calls, ['begin', 'close']);
          expect(provider.controller.hasListener, isFalse);
        },
      );
    }
  }

  for (final hasContacts in [false, true]) {
    testWidgets(
      'widget requires authorization and contacts (contacts=$hasContacts)',
      (tester) async {
        provider.on = false;
        final sos = SosCoordinator(
          trigger: SosTrigger.homeScreenWidget,
          contacts: hasContacts ? saved.recipients : [],
          testMode: false,
          authorized: false,
          location: SafetyLocation(provider: provider),
          readSettings: () async =>
              saved.configure(testMode: false, smsAuthorized: false),
        );
        addTearDown(sos.dispose);
        sos.start();
        await tester.pump(countdown);
        expect(
          sos.state,
          hasContacts ? SosState.disabled : SosState.noContacts,
        );
        expect(sos.sms.submitted, isFalse);
        if (hasContacts) {
          expect(sos.payload?.trigger, SosTrigger.homeScreenWidget);
        }
      },
    );
  }

  testWidgets('widget interruption cannot restart on resume', (tester) async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final calls = <String>[];
    binding.raster = Completer<void>()..complete();
    addTearDown(() => binding.raster = null);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(tileChannel, (
      call,
    ) async {
      calls.add(call.method);
      return call.method == 'begin' ? true : null;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SosSheet(
            trigger: SosTrigger.homeScreenWidget,
            contacts: saved.recipients,
            testMode: false,
            authorized: true,
            location: SafetyLocation(provider: provider),
            readSettings: () => fail('interrupted SOS reached authorization'),
            manageContacts: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2'), findsOneWidget);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(countdown);
    expect(calls, ['begin', 'close']);
    expect(provider.controller.hasListener, isFalse);
  });

  testWidgets(
    'one event, concurrent approximate fix, three seconds, one verified payload',
    (tester) async {
      provider.level = LocationAccuracyStatus.reduced;
      final sos = event()..start();
      final id = sos.id;
      sos.start();
      expect(sos.remaining, 3);
      await tester.pump();
      expect(provider.controller.hasListener, isTrue);
      provider.controller.add(point(2));
      await tester.pump(const Duration(milliseconds: 2999));
      expect(provider.controller.hasListener, isFalse);
      expect(sos.remaining, 1);
      expect(capture.calls, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      sos.start();
      final payload = capture.calls.single;
      expect(payload.id, id);
      expect(payload.recipients, [first, second]);
      expect(payload.message, endsWith(smsTimestamp(sos.created)));
      expect(payload.message, contains('Approx.'));
      expect(
        payload.message,
        contains('GPS: Latitude: 0.000000, Longitude: 0.000000'),
      );
      expect(sos.state, SosState.simulated);
    },
  );

  testWidgets('timeout uses labeled cache; ignores weak or mocked readings', (
    tester,
  ) async {
    provider.cache = point(120);
    final sos = event()..start();
    provider.controller.add(point(1, error: 6000));
    provider.controller.add(point(1, mock: true));
    await tester.pump(countdown);
    expect(sos.state, SosState.preparing);
    await tester.pump(countdown);
    expect(capture.calls.single.message, contains('Last known: 120s ago.'));
    expect(capture.calls.single.message, contains('Accuracy: 80m.'));
    expect(provider.controller.hasListener, isFalse);
  });

  for (final stale in [true, false]) {
    testWidgets('timeout without usable cache (stale: $stale)', (tester) async {
      if (stale) provider.cache = point(301);
      final sos = event()..start();
      await tester.pump(budget);
      expect(sos.fix?.issue, LocationIssue.timeout);
      expect(capture.calls.single.message, contains('Location unavailable.'));
      expect(capture.calls.single.message, isNot(contains('https')));
    });
  }

  for (final issue in [
    LocationIssue.disabled,
    LocationIssue.permission,
    LocationIssue.blocked,
  ]) {
    testWidgets('continues without a fix for $issue', (tester) async {
      provider.on = issue != LocationIssue.disabled;
      provider.access = issue == LocationIssue.blocked
          ? LocationPermission.deniedForever
          : LocationPermission.denied;
      final sos = event()..start();
      await tester.pump(countdown);
      expect(sos.fix?.issue, issue);
      expect(provider.controller.hasListener, isFalse);
      expect(capture.calls.single.location.position, isNull);
    });
  }

  testWidgets('cancel during preparation releases GPS and ignores late fixes', (
    tester,
  ) async {
    final old = event()..start();
    await tester.pump(countdown);
    expect(old.state, SosState.preparing);
    old.cancel();
    expect(provider.controller.hasListener, isFalse);
    final previous = provider;
    provider = FakeProvider()..on = false;
    final next = event()..start();
    previous.controller.add(point(1));
    await tester.pump(budget);
    expect(old.state, SosState.cancelled);
    expect(next.id, isNot(old.id));
    expect(capture.calls.single.id, next.id);
    expect(next.fix?.position, isNull);
  });

  testWidgets(
    'revalidation excludes deleted, disabled, added and renumbered contacts',
    (tester) async {
      provider.on = false;
      final third = TrustedContact(name: 'C', phone: '+12025550101');
      saved = saved.upsert(third);
      final sos = event()..start();
      saved = saved
          .remove(first.id)
          .upsert(
            TrustedContact(
              id: second.id,
              name: 'B',
              phone: second.phone,
              selected: false,
            ),
          )
          .upsert(
            TrustedContact(id: third.id, name: 'C', phone: '+12025550102'),
          )
          .upsert(TrustedContact(name: 'D', phone: first.phone));
      await tester.pump(countdown);
      expect(sos.state, SosState.noContacts);
      expect(capture.calls, isEmpty);
    },
  );

  testWidgets('cancellation while re-reading storage prevents handoff', (
    tester,
  ) async {
    provider.on = false;
    final pending = Completer<SafetySettings>();
    final sos = event(read: () => pending.future)..start();
    await tester.pump(countdown);
    sos.cancel();
    pending.complete(saved);
    await tester.pump();
    expect(sos.state, SosState.cancelled);
    expect(capture.calls, isEmpty);
  });

  testWidgets('failure is terminal and cannot retry the same dispatch', (
    tester,
  ) async {
    provider.on = false;
    capture.fail = true;
    final sos = event()..start();
    await tester.pump(countdown);
    sos.start();
    await tester.pump(budget);
    expect(sos.state, SosState.failed);
    expect(capture.calls, hasLength(1));
  });

  for (final trigger in [
    SosTrigger.shake,
    SosTrigger.voice,
    SosTrigger.impact,
  ]) {
    testWidgets('$trigger rehearsal shows 3, 2, 1 and allows cancellation', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var reads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => SosSheet(
                    trigger: trigger,
                    contacts: saved.recipients,
                    readSettings: () async {
                      reads++;
                      return saved;
                    },
                    testMode: true,
                    location: SafetyLocation(
                      provider: provider,
                      now: () => time,
                    ),
                    manageContacts: () {},
                  ),
                ),
                child: const Text('Rehearse'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Rehearse'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('3'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('2'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('1'), findsOneWidget);
      await tester.tap(find.text('Cancel SOS'));
      await tester.pumpAndSettle();
      await tester.pump(budget);
      expect(reads, 0);
      expect(find.byType(SosSheet), findsNothing);
      expect(provider.controller.hasListener, isFalse);
    });
    testWidgets('$trigger cannot use live SMS even with manual authorization', (
      tester,
    ) async {
      provider.on = false;
      final live = saved.configure(testMode: false, smsAuthorized: true);
      final sos = SosCoordinator(
        trigger: trigger,
        contacts: live.recipients,
        readSettings: () async => live,
        testMode: false,
        authorized: true,
        location: SafetyLocation(provider: provider, now: () => time),
      );
      addTearDown(sos.dispose);
      sos.start();
      await tester.pump(countdown);
      expect(sos.state, SosState.disabled);
      expect(sos.sms.started, isFalse);
    });
  }

  for (final interruption in [
    AppLifecycleState.inactive,
    AppLifecycleState.paused,
  ]) {
    testWidgets('$interruption cancels the active modal and never resumes it', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SosSheet(
              contacts: saved.recipients,
              readSettings: () async => saved,
              location: SafetyLocation(provider: provider, now: () => time),
              testMode: true,
              manageContacts: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(interruption);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(budget);
      expect(find.textContaining('SOS cancelled'), findsOneWidget);
      expect(provider.controller.hasListener, isFalse);
    });
  }
}
