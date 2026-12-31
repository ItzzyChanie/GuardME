import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/guardian.dart';
import 'package:guardme/features/profile.dart' show dark;
import 'package:guardme/features/sos/sos_sheet.dart';
import 'package:guardme/main.dart';
import 'package:guardme/services/history.dart';
import 'package:guardme/services/safety_services.dart';
import 'package:guardme/services/sos_coordinator.dart';
import 'package:guardme/services/safety_location.dart';

class _Offline extends LocationProvider {
  @override
  Future<bool> enabled() async => false;
}

void main() {
  testWidgets('four Guardian status icons share the original row', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SizedBox(width: 320, child: GuardianPanel())),
      ),
    );
    await t.pumpAndSettle();
    final icons = [
      Icons.shield_outlined,
      Icons.mic_none,
      Icons.sensors,
      Icons.personal_injury_outlined,
    ];
    final positions = icons
        .map((icon) => t.getCenter(find.byIcon(icon)))
        .toList();
    expect(positions.map((p) => p.dy).toSet(), hasLength(1));
    expect(positions.last.dx, greaterThan(positions[2].dx));
    expect(find.text('Hard Fall\nDetection'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  for (final state in [
    'Off',
    'Starting',
    'Paused',
    'Monitoring - Test',
    'Unavailable',
    'SOS in progress',
  ]) {
    testWidgets('fall status $state follows native pairs', (t) async {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('guardme/motion'),
        (call) async => {
          'available': true,
          'fall': state != 'Off',
          'fallStatus': state,
          'fallAvailable': true,
          'fallTest': true,
        },
      );
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
            child: const Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(width: 320, child: GuardianPanel()),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text(state), findsWidgets);
      expect(find.byIcon(Icons.personal_injury_outlined), findsOneWidget);
      expect(find.bySemanticsLabel('Hard Fall Detection'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('live monitoring requires explicit informed consent', (t) async {
    final changes = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('guardme/motion'),
      (call) async {
        if (call.method != 'state') changes.add(call.method);
        return {
          'available': true,
          'fallAvailable': true,
          'fallLive': true,
          'fallStatus': 'Off',
        };
      },
    );
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: GuardianPanel(settings: true)),
        ),
      ),
    );
    await t.pumpAndSettle();
    for (final button in ['Cancel', 'Enable live alerts']) {
      await t.tap(find.text('Hard Fall Detection'));
      await t.pumpAndSettle();
      expect(find.textContaining('miss falls'), findsOneWidget);
      expect(changes, isEmpty);
      await t.tap(find.text(button));
      await t.pumpAndSettle();
    }
    expect(changes, ['confirmLiveFall']);
    await t.pumpWidget(const SizedBox());
  });
  for (final mode in ['test', 'live', 'missing']) {
    testWidgets('original switch order and opt-in $mode', (t) async {
      var on = false;
      final changes = <bool>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('guardme/motion'),
        (call) async {
          if (call.method == 'fall') {
            on = call.arguments == true;
            changes.add(on);
          }
          return {
            'available': true,
            'fallAvailable': mode != 'missing',
            'fallTest': mode != 'live',
            'fall': on,
            'fallStatus': on ? 'Starting' : 'Off',
          };
        },
      );
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: GuardianPanel(settings: true)),
          ),
        ),
      );
      await t.pumpAndSettle();
      final row = find.text('Hard Fall Detection');
      expect(
        t.getTopLeft(find.text('Voice Detection')).dy,
        lessThan(t.getTopLeft(row).dy),
      );
      expect(
        t.getTopLeft(row).dy,
        lessThan(t.getTopLeft(find.text('Motion Detection')).dy),
      );
      expect(find.byIcon(Icons.personal_injury_outlined), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        await t.tap(row);
        await t.pumpAndSettle();
      }
      expect(changes, mode == 'test' ? [true, false] : <bool>[]);
      await t.pumpWidget(const SizedBox());
    });
  }
  for (final action in [
    'expire',
    'dark large cancel',
    'cancel',
    'stale',
    'interrupt',
    'invisible',
  ]) {
    testWidgets('native impact to shared sheet $action', (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      final large = action == 'dark large cancel';
      final cancel = large || action == 'cancel';
      if (large) {
        final previous = dark.value;
        addTearDown(() => dark.value = previous);
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        t.view.physicalSize = const Size(320, 640);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        FlutterSecureStorage.setMockInitialValues({'dark': 'true'});
        dark.value = true;
      }
      interruptedFall.value = null;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('guardme/voiceTest'),
        (call) async => 'inactive',
      );
      const ticket = int.fromEnvironment('REPLAY_TICKET', defaultValue: 71);
      final calls = <String>[];
      final records = <EmergencyEvent>[];
      var sends = 0;
      messenger.setMockMethodCallHandler(fallChannel, (call) async {
        calls.add(call.method);
        if (call.method == 'claim') return action != 'stale';
        if (call.method == 'visible') {
          expect(call.arguments, {'id': ticket, 'seconds': 3, 'test': true});
          return action != 'invisible';
        }
        return true;
      });
      messenger.setMockMethodCallHandler(History.channel, (call) async {
        if (call.method == 'record') {
          records.add(EmergencyEvent(call.arguments));
        }
        return null;
      });
      messenger.setMockMethodCallHandler(
        const MethodChannel('guardme/emergency_sms'),
        (call) async {
          if (call.method == 'submit') sends++;
          return null;
        },
      );
      await t.pumpWidget(const MainApp());
      await t.pumpAndSettle();
      void send(String method) => messenger.handlePlatformMessage(
        fallChannel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall(method, ticket),
        ),
        (_) {},
      );
      send('candidate');
      send('candidate');
      await t.pumpAndSettle();
      expect(calls.where((c) => c == 'claim'), hasLength(1));
      if (action == 'stale' || action == 'invisible') {
        expect(find.byType(SosSheet), findsNothing);
        expect(records, isEmpty);
      } else {
        expect(find.byType(SosSheet), findsOneWidget);
        expect(find.text('Triggered by Hard Fall Detection'), findsOneWidget);
        expect(find.text('Cancel SOS'), findsOneWidget);
        if (large) {
          final sheet = t.element(find.byType(SosSheet));
          expect(Theme.of(sheet).brightness, Brightness.dark);
          expect(MediaQuery.textScalerOf(sheet).scale(10), 20);
          expect(find.text('Cancel SOS').hitTestable(), findsOneWidget);
          expect(find.text('3'), findsOneWidget);
        }
        if (cancel) {
          await t.tap(find.text('Cancel SOS'));
        } else if (action == 'interrupt') {
          send('interrupted');
        }
        await t.pump(const Duration(seconds: 4));
        await t.pumpAndSettle();
        expect(records.map((r) => r.id).toSet(), hasLength(1));
        expect(records.last.method, 'Hard Fall Detection');
        expect(
          records.last.status,
          action == 'expire' ? 'Simulation complete' : 'Cancelled',
        );
        expect(records.every((r) => r.test && !r.counted), true);
        if (!cancel) await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
      expect(calls, contains('finish'));
      expect(sends, 0);
      await t.pumpWidget(const SizedBox());
    });
  }
  for (final simulation in [true, false]) {
    testWidgets(
      'impact sheet accurately labels SMS during and after countdown test=$simulation',
      (t) async {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        final settings = SafetySettings(
          testMode: simulation,
          smsAuthorized: true,
        );
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(fallChannel, (
          call,
        ) async {
          if (call.method == 'visible') {
            expect(call.arguments['test'], simulation);
          }
          return true;
        });
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(smsChannel, (
          call,
        ) async {
          fail('No eligible contacts');
        });
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SosSheet(
                contacts: const [],
                trigger: SosTrigger.impact,
                fallId: 112,
                testMode: simulation,
                authorized: true,
                readSettings: () async => settings,
                manageContacts: () {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('3'), findsOneWidget);
        for (final elapsed in [0, 4]) {
          await t.pump(Duration(seconds: elapsed));
          expect(
            find.text('REAL SMS \u00b7 HARD FALL SOS'),
            simulation ? findsNothing : findsOneWidget,
          );
          expect(
            find.text('SIMULATION \u00b7 NO SMS'),
            simulation ? findsOneWidget : findsNothing,
          );
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  for (final mode in [true, false]) {
    testWidgets('impact with contacts rechecks Test Mode $mode', (t) async {
      final saved = SafetySettings(
        contacts: [TrustedContact(name: 'A', phone: '+12025550103')],
      );
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        fallChannel,
        (call) async => true,
      );
      final sos = SosCoordinator(
        trigger: SosTrigger.impact,
        fallId: 88,
        contacts: saved.recipients,
        readSettings: () async =>
            saved.configure(testMode: mode, smsAuthorized: true),
        location: SafetyLocation(provider: _Offline()),
      );
      addTearDown(sos.dispose);
      sos.start();
      await t.pump(const Duration(seconds: 3));
      await t.pump(const Duration(seconds: 4));
      expect(sos.state, mode ? SosState.simulated : SosState.cancelled);
      expect(sos.sms.started, false);
      expect(supportsLiveTrigger(SosTrigger.impact), false);
    });
  }
}
