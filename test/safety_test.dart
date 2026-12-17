import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:guardme/features/sos/sos_sheet.dart';
import 'package:guardme/main.dart';
import 'package:guardme/services/safety_services.dart';

class _MemoryStorage extends SafetyStorage {
  SafetySettings settings = const SafetySettings();

  @override
  Future<SafetySettings> read() async => settings;

  @override
  Future<void> write(SafetySettings value) async => settings = value;
}

class _UnavailableLocation extends SafetyLocation {
  @override
  Future<LocationResult> get({required bool requestPermission}) async =>
      (status: 'Location lookup timed out.', position: null);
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

  testWidgets('preview routes and variants stay local on a compact phone', (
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
    await tap('Report Danger');
    await tap('Poor Lighting');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Tips');
    expect(find.text('Safety Guides'), findsOneWidget);
    await tap('More');
    await tap('Settings');
    await tap('More');
    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await tester.pumpAndSettle();
    await tap('Onboarding');
    for (var i = 0; i < 5; i++) {
      await tap('Next');
    }
    await tap('Done');
    await tap('Login');
    await tester.drag(find.byType(ListView), const Offset(0, -550));
    await tester.pumpAndSettle();
    await tap('Sign Up');
    expect(find.text('Join GuardME'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Login variant');
    expect(find.text('Welcome Back'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Alternate Home');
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
    'prepare a timestamped draft with a map link and estimated accuracy',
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
      expect(draft, contains('2026-12-17T12:00:00.000Z'));
      expect(draft, contains('±75 m'));
      expect(draft, contains('https://maps.google.com/?q=14.58000,121.01000'));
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

    await tester.tap(find.text('Simulate opening Messages'));
    await tester.pumpAndSettle();
    expect(
      find.text('Test complete. Simulated message preparation.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Simulate opening dialer'));
    await tester.pumpAndSettle();
    expect(
      find.text('Test complete. Simulated dialer handoff.'),
      findsOneWidget,
    );
    expect(calls, isEmpty);
  });

  testWidgets('location failure still leaves a usable draft and dialer', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SosSheet(
            contacts: [TrustedContact(name: 'Example', phone: '000')],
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
    expect(calls, isEmpty);

    await tester.tap(find.text('Text Example'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'sms');
    expect(calls.single.arguments['phone'], '000');
    expect(calls.single.arguments['body'], contains('Location unavailable.'));
    expect(
      find.text('Messages opened. Review the draft and tap Send there.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Open phone dialer'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'dial');
    expect(calls.last.arguments['phone'], isNull);
  });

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

  testWidgets('live SOS without contacts can still hand off to the dialer', (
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

    await tester.tap(find.text('Open phone dialer'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'dial');
    expect(calls.single.arguments['phone'], isNull);
  });
}
