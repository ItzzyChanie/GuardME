import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:guardme/services/safety_services.dart';
import 'package:guardme/services/safety_location.dart';
import 'package:guardme/services/automatic_location.dart';
import 'package:guardme/services/sos_coordinator.dart';
import 'sos_test.dart' show FakeProvider, point, time;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storage = SafetyStorage();
  const precise = LocationAccuracyStatus.precise;
  late FakeProvider provider;
  late DateTime now;
  late int elapsed, boot;
  late LastKnownLocationStore store;
  final contact = TrustedContact(name: 'Synthetic', phone: '+12025550102');
  final settings = SafetySettings(
    contacts: [contact],
    saveLocation: true,
    smsAuthorized: true,
  );
  LocationClock clock() =>
      LocationClock(now.millisecondsSinceEpoch, elapsed, boot);
  LastKnownLocationStore create() => LastKnownLocationStore(
    storage: storage,
    provider: provider,
    clock: () async => clock(),
  );
  void advance(int seconds) {
    now = now.add(Duration(seconds: seconds));
    elapsed += seconds * 1000;
  }

  SafetyLocation request() =>
      SafetyLocation(provider: provider, store: store, now: () => now);
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    now = time;
    elapsed = 36000000;
    boot = 2;
    provider = FakeProvider();
    store = create();
    await storage.write(settings);
  });
  test(
    'D3 silent stream waits for deadline and binds only the rehearsed saved fix',
    () async {
      const silent = SavedOnlyProvider();
      expect(await silent.last(), isNull);
      final stream = silent.positions().listen(
        (_) => fail('Unexpected fix'),
        onDone: () => fail('Early termination'),
      );
      await Future<void>.delayed(const Duration(seconds: 6));
      await stream.cancel();
      final position = point(90);
      LocationResult candidate(int seconds, {String source = 'GuardME'}) =>
          LocationResult.fix(
            position,
            true,
            Duration(seconds: seconds),
            precise,
            source: source,
          );
      final preview = D3Preview(contact, candidate(90));
      expect(preview.matches(contact, candidate(120)), isTrue);
      expect(preview.matches(contact, candidate(301)), isFalse);
      expect(
        preview.matches(contact, candidate(120, source: 'android')),
        isFalse,
      );
      expect(
        preview.matches(
          TrustedContact(name: 'Other', phone: contact.phone),
          candidate(120),
        ),
        isFalse,
      );
      expect(
        preview.matches(
          contact,
          LocationResult.fix(
            point(80),
            true,
            const Duration(seconds: 80),
            precise,
            source: 'GuardME',
          ),
        ),
        isFalse,
      );
      expect(
        preview.matches(
          contact,
          const LocationResult.missing(LocationIssue.timeout),
        ),
        isFalse,
      );
    },
  );
  test(
    'automatic refresh requires separate opt-in and survives contact edits',
    () async {
      expect((await storage.read()).autoRefresh, isFalse);
      await storage.write(settings.configure(autoRefresh: true));
      final enabled = await storage.read();
      expect(enabled.upsert(contact).remove(contact.id).autoRefresh, isTrue);
      expect(enabled.configure(testMode: false).autoRefresh, isTrue);
      expect(
        enabled
            .configure(saveLocation: false)
            .configure(saveLocation: true)
            .autoRefresh,
        isFalse,
      );
    },
  );
  test('only separate reliable stationary fixes slow down refresh', () {
    final current = point(0, error: 10);
    expect(refreshInterval(null, current).inSeconds, 60);
    expect(refreshInterval(current, current).inSeconds, 60);
    expect(refreshInterval(point(60), current).inSeconds, 60);
    expect(refreshInterval(point(60, error: 10), current).inSeconds, 180);
    expect(refreshInterval(point(301, error: 10), current).inSeconds, 60);
  });
  testWidgets(
    'automatic checks start immediately, repeat, and stop without SMS',
    (tester) async {
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(AutomaticLocation.channel, (
        call,
      ) async {
        calls.add(call.method);
        return true;
      });
      messenger.setMockMethodCallHandler(
        smsChannel,
        (call) async => fail('Unexpected SMS operation'),
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(AutomaticLocation.channel, null);
        messenger.setMockMethodCallHandler(smsChannel, null);
      });
      await storage.write(settings.configure(autoRefresh: true));
      var requests = 0;
      final service = AutomaticLocation(
        store,
        create: () {
          requests++;
          provider = FakeProvider();
          provider.controller.add(point(1, error: 10));
          return request();
        },
      );
      final start = service.enable();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      await start;
      expect(requests, 1);
      expect(await storage.readFix(), isNotNull);
      await tester.pump(const Duration(seconds: 61));
      expect(requests, 2);
      service.disable();
      await tester.pump(const Duration(minutes: 4));
      expect(requests, 2);
      expect(calls.last, 'stop');
      service.dispose();
    },
  );
  test('consent is off on fresh and existing installs', () async {
    FlutterSecureStorage.setMockInitialValues({});
    expect((await storage.read()).saveLocation, isFalse);
    FlutterSecureStorage.setMockInitialValues({
      'safety_settings_v1': '{"contacts":[],"testMode":true}',
    });
    expect((await storage.read()).saveLocation, isFalse);
    expect(await store.save(point(1), precise), isFalse);
    expect(await storage.readFix(), isNull);
  });
  test(
    'one versioned record survives a new instance with original timestamp',
    () async {
      await store.save(point(8), precise);
      final raw = await storage.readFix();
      final saved = SavedFix.decode(raw!);
      expect(saved.encode(), raw);
      advance(61);
      final restored = await create().eligible();
      expect(restored!.position.timestamp, point(8).timestamp);
      expect(restored.ageAt(clock())!.inSeconds, 69);
      expect(restored.precision, precise);
      expect(restored.source, 'device');
    },
  );
  test(
    'concurrent replacement never creates history or rolls back to older fixes',
    () async {
      await Future.wait([
        for (final seconds in [99, 1, 44, 10, 100])
          store.save(point(seconds), precise),
      ]);
      expect((await store.inspect())!.position.timestamp, point(1).timestamp);
      expect(
        (await const FlutterSecureStorage().readAll()).keys,
        unorderedEquals(['safety_settings_v1', SafetyStorage.locationKey]),
      );
      expect(await store.save(point(1, error: 10), precise), isTrue);
      expect(await store.save(point(1, error: 400), precise), isFalse);
    },
  );
  test(
    'invalid, mocked and future positions cannot replace good data',
    () async {
      await store.save(point(12), precise);
      for (final p in [
        point(-1),
        point(0, mock: true),
        point(0, error: 0),
        point(0, error: 5001),
        point(301),
      ]) {
        expect(await store.save(p, precise), isFalse);
      }
      expect((await store.inspect())!.position.timestamp, point(12).timestamp);
    },
  );
  test(
    'five minutes eligible, older retained only to thirty minutes',
    () async {
      await store.save(point(0), precise);
      advance(300);
      expect(await store.eligible(), isNotNull);
      advance(1);
      expect(await store.eligible(), isNull);
      expect(await storage.readFix(), isNotNull);
      advance(1499);
      expect(await create().inspect(), isNull);
      expect(await storage.readFix(), isNull);
      expect((await storage.read()).contacts.single.id, contact.id);
    },
  );
  test(
    'short retention deletes at boundary and corrupted record removed',
    () async {
      await storage.write(settings.configure(retentionMinutes: 5));
      await store.save(point(1), precise);
      advance(299);
      expect(await store.inspect(), isNull);
      await storage.writeFix('invalid');
      expect(await store.inspect(), isNull);
      expect(await storage.readFix(), isNull);
    },
  );
  for (final change in ['boot', 'rollback', 'forward', 'monotonic']) {
    test('rejects uncertain age on $change', () async {
      await store.save(point(30), precise);
      switch (change) {
        case 'boot':
          boot++;
        case 'rollback':
          now = now.subtract(const Duration(seconds: 10));
        case 'forward':
          now = now.add(const Duration(minutes: 1));
        case 'monotonic':
          elapsed--;
      }
      expect(await create().inspect(), isNull);
      expect(await storage.readFix(), isNull);
    });
  }
  test(
    'delete cancels a pending write and preserves preferences and contacts',
    () async {
      final write = store.save(point(1), precise);
      await store.delete();
      await write;
      expect(await storage.readFix(), isNull);
      await store.save(point(0), precise);
      await store.delete();
      expect(await store.eligible(), isNull);
      final restored = await storage.read();
      expect(restored.recipients.single.id, contact.id);
      expect(restored.smsAuthorized, isTrue);
      expect(restored.saveLocation, isTrue);
      expect(restored.testMode, isTrue);
    },
  );
  test('disable erases and blocks later writes', () async {
    await store.save(point(1), precise);
    await storage.write(settings.configure(saveLocation: false));
    expect(await storage.readFix(), isNull);
    expect(await store.save(point(0), precise), isFalse);
    expect((await storage.read()).smsAuthorized, isTrue);
  });
  test('permission revocation deletes and rejects further saving', () async {
    await store.save(point(1), precise);
    provider.access = LocationPermission.deniedForever;
    expect(await store.inspect(), isNull);
    expect(await storage.readFix(), isNull);
    expect(await store.save(point(0), precise), isFalse);
  });
  test(
    'precision downgrade cannot reveal previously precise location',
    () async {
      await store.save(point(1), precise);
      provider.level = LocationAccuracyStatus.reduced;
      expect(await store.eligible(), isNull);
      expect(await store.save(point(0), provider.level), isTrue);
      expect((await create().inspect())!.precision, provider.level);
    },
  );
  for (final android in [null, 30, 150]) {
    testWidgets('timeout compares encrypted and Android cache ($android)', (
      tester,
    ) async {
      await store.save(point(90), precise);
      if (android != null) provider.cache = point(android);
      final location = request();
      final pending = location.get();
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      final result = await location.authorized(await pending);
      expect(result.source, android == 30 ? 'android' : 'GuardME');
      expect(result.age.inSeconds, android == 30 ? 30 : 90);
      expect(result.cached, isTrue);
      expect(provider.controller.hasListener, isFalse);
    });
  }
  testWidgets('revocation during timeout blocks a previously loaded fix', (
    tester,
  ) async {
    await store.save(point(10), precise);
    final location = request();
    final pending = location.get();
    await tester.pump();
    provider.access = LocationPermission.denied;
    await tester.pump(const Duration(seconds: 6));
    expect((await location.authorized(await pending)).position, isNull);
    expect(await storage.readFix(), isNull);
  });
  testWidgets('fresh takes priority, persists and only simulates', (
    tester,
  ) async {
    await store.save(point(20), precise);
    final sos = SosCoordinator(
      contacts: settings.contacts,
      readSettings: storage.read,
      location: request(),
    )..start();
    await tester.pump();
    provider.controller.add(point(2));
    await tester.pump(const Duration(seconds: 3));
    expect(sos.state, SosState.simulated);
    expect(sos.sms.submitted, isFalse);
    expect(sos.payload!.location.cached, isFalse);
    expect((await create().eligible())!.position.timestamp, point(2).timestamp);
    sos.dispose();
  });
  testWidgets('cancelled acquisition cannot overwrite cache', (tester) async {
    await store.save(point(90), precise);
    final sos = SosCoordinator(
      contacts: settings.contacts,
      readSettings: storage.read,
      location: request(),
    )..start();
    await tester.pump();
    provider.controller.add(point(3));
    await tester.pump();
    sos.cancel();
    await tester.pump(const Duration(seconds: 6));
    expect((await store.inspect())!.position.timestamp, point(90).timestamp);
    expect(sos.payload, isNull);
    expect(sos.sms.submitted, isFalse);
    sos.dispose();
  });
  testWidgets('expired cache yields location-free simulated payload', (
    tester,
  ) async {
    await store.save(point(0), precise);
    advance(1801);
    final sos = SosCoordinator(
      contacts: settings.contacts,
      readSettings: storage.read,
      location: request(),
    )..start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    expect(sos.state, SosState.simulated);
    expect(sos.payload!.message, contains('Location unavailable'));
    expect(await storage.readFix(), isNull);
    expect(sos.sms.submitted, isFalse);
    sos.dispose();
  });
  testWidgets(
    'cached reduced fix is labeled with age and approximate accuracy',
    (tester) async {
      provider.level = LocationAccuracyStatus.reduced;
      await store.save(point(130), provider.level);
      final sos = SosCoordinator(
        contacts: settings.contacts,
        readSettings: storage.read,
        location: request(),
      )..start();
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(sos.state, SosState.simulated);
      expect(sos.payload!.location.source, 'GuardME');
      expect(sos.payload!.message, contains('Last known: 130s ago. Approx.'));
      expect(sos.payload!.message, isNot(contains('http')));
      expect(sos.sms.submitted, isFalse);
      sos.dispose();
    },
  );
}
