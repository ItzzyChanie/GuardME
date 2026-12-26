import 'package:guardme/services/link_free_sms.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:guardme/features/sos/sos_sheet.dart';
import 'package:guardme/main.dart';
import 'package:guardme/services/safety_services.dart';
import 'package:guardme/services/safety_location.dart';

class _MemoryStorage extends SafetyStorage {
  SafetySettings settings = const SafetySettings();

  @override
  Future<SafetySettings> read() async => settings;

  @override
  Future<void> write(SafetySettings value) async => settings = value;
}

class _UnavailableLocation extends SafetyLocation {
  @override
  Future<LocationResult> get() async =>
      const LocationResult.missing(LocationIssue.timeout);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('guardme/communication');
  final platform =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    platform.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
  });

  tearDown(() => platform.setMockMethodCallHandler(channel, null));

  testWidgets('re-authorizing SMS in Settings updates Home for one contact', (
    tester,
  ) async {
    const sms = MethodChannel('guardme/emergency_sms');
    platform.setMockMethodCallHandler(sms, (call) async {
      expect(call.method, anyOf('check', 'request'));
      return {'permission': 'granted', 'service': 'ready'};
    });
    addTearDown(() => platform.setMockMethodCallHandler(sms, null));
    final storage = _MemoryStorage()
      ..settings = SafetySettings(
        contacts: [TrustedContact(name: 'A', phone: '+12025550101')],
        testMode: false,
        smsAuthorized: true,
      );
    await tester.pumpWidget(MainApp(storage: storage));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('More');
    await tap('Settings');
    const setting = 'Automatic Emergency SMS';
    await tester.scrollUntilVisible(
      find.text(setting),
      300,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tap(setting);
    expect(storage.settings.smsAuthorized, isFalse);
    await tap(setting);
    await tap('Authorize');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(storage.settings.smsAuthorized, isTrue);
    expect(find.text('Home'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Home');
    expect(find.text('Automatic Emergency SMS is disabled.'), findsNothing);
    final contactCount = find.text('1 trusted contact selected.');
    final scrollHint = find.byTooltip('Scroll to Safety Analytics');
    expect(contactCount, findsOneWidget);
    expect(scrollHint, findsOneWidget);
    expect(
      tester.getTopLeft(scrollHint).dy,
      greaterThan(tester.getBottomLeft(contactCount).dy),
    );
    expect(storage.settings.testMode, isFalse);
    expect(calls, isEmpty);
  });

  testWidgets('settings opens without tabs and More has no design gallery', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MainApp(storage: _MemoryStorage()));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target.first);
      await tester.pumpAndSettle();
      await tester.tap(target.first);
      await tester.pumpAndSettle();
    }

    await tap('Map');
    expect(find.text('Report Danger'), findsNothing);
    expect(find.text('Search destination'), findsOneWidget);
    expect(find.byIcon(Icons.mic_none), findsNothing);
    await tap('Tips');
    expect(find.text('Safety Guides'), findsOneWidget);
    await tap('More');
    expect(find.text('Settings').hitTestable(), findsOneWidget);
    await tap('Settings');
    for (final tab in ['Home', 'Map', 'Contacts', 'Tips', 'More']) {
      expect(find.text(tab), findsNothing);
    }
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await tester.pumpAndSettle();
    for (final label in [
      'Design previews',
      'Onboarding',
      'Login',
      'Login variant',
      'Registration',
      'Alternate Home',
    ]) {
      expect(find.text(label), findsNothing);
    }
    await tap('Home');
    expect(find.text('SOS'), findsOneWidget);
    expect(calls, isEmpty);
  });

  test('normalizes entered phone numbers and rejects unsafe separators', () {
    expect(
      TrustedContact.normalizePhone('+63 (917) 000-1234'),
      '+639170001234',
    );
    expect(TrustedContact.normalizePhone('123;456'), isNull);
    expect(TrustedContact.normalizePhone('12'), isNull);
  });

  test(
    'prepare a timestamped draft with labeled coordinates and estimated accuracy',
    () {
      final time = DateTime.utc(2026, 12, 17, 12);
      final position = Position(
        longitude: 121.01,
        latitude: 14.58,
        timestamp: time,
        accuracy: 75,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      );
      final draft = emergencyMessage(time, position);
      expect(draft, contains(smsTimestamp(time)));
      expect(draft, contains('75m'));
      expect(
        draft,
        contains('GPS: Latitude: 14.580000, Longitude: 121.010000'),
      );
    },
  );

  testWidgets(
    'cancelling the countdown prevents emergency options and handoff',
    (tester) async {
      await tester.pumpWidget(MainApp(storage: _MemoryStorage()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SOS'));
      await tester.pumpAndSettle();
      expect(find.text('Preparing SOS'), findsOneWidget);

      await tester.tap(find.text('Cancel SOS'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Emergency options'), findsNothing);
      expect(calls, isEmpty);
    },
  );

  testWidgets('practice mode keeps both actions off the platform channel', (
    tester,
  ) async {
    await tester.pumpWidget(MainApp(storage: _MemoryStorage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('No eligible emergency contacts'),
      findsOneWidget,
    );
    const practice = SafetyCommunication(testMode: true);
    expect(await practice.sms('000', 'test'), Handoff.simulated);
    expect(await practice.dial(), Handoff.simulated);
    expect(calls, isEmpty);
  });

  testWidgets(
    'location failure still prepares a draft without opening external apps',
    (tester) async {
      final settings = SafetySettings(
        contacts: [TrustedContact(name: 'Example', phone: '+12025550104')],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SosSheet(
              contacts: settings.recipients,
              readSettings: () async => settings,
              testMode: false,
              location: _UnavailableLocation(),
              manageContacts: () {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Location lookup timed out.'), findsOneWidget);
      expect(find.text('Test completed. No SMS sent.'), findsOneWidget);
      await tester.tap(find.text('Preview simulated message'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Location unavailable.'), findsOneWidget);
      expect(calls, isEmpty);
    },
  );

  test(
    'legacy communication adapter sends a location-free draft to the mock channel',
    () async {
      const adapter = SafetyCommunication(testMode: false);
      expect(
        await adapter.sms('000', emergencyMessage(DateTime.utc(2026), null)),
        Handoff.opened,
      );
      expect(calls.single.method, 'sms');
      expect(calls.single.arguments['phone'], '000');
      expect(calls.single.arguments['body'], contains('Location unavailable.'));
      expect(await adapter.dial(), Handoff.opened);
      expect(calls.last.method, 'dial');
      expect(calls.last.arguments['phone'], isNull);
    },
  );
  testWidgets('saving a contact updates SOS readiness through storage', (
    tester,
  ) async {
    final storage = _MemoryStorage();
    await tester.pumpWidget(MainApp(storage: storage));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add trusted contact'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Example');
    await tester.enterText(find.byType(TextFormField).last, '+63 917 000 1234');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(storage.settings.contacts.single.phone, '+639170001234');
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('1 trusted contact selected.'), findsOneWidget);
  });

  testWidgets('SOS without contacts stays simulated with test mode off', (
    tester,
  ) async {
    final storage = _MemoryStorage()
      ..settings = const SafetySettings(testMode: false);
    await tester.pumpWidget(MainApp(storage: storage));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Manage trusted contacts').last, findsOneWidget);
    expect(calls, isEmpty);

    expect(find.text('Open phone dialer'), findsNothing);
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(
      find.textContaining('No eligible emergency contacts'),
      findsOneWidget,
    );
  });
}
