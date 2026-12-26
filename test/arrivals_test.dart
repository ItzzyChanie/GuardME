import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/arrivals_page.dart';
import 'package:guardme/features/dashboard.dart';
import 'package:guardme/services/arrivals.dart';

class _ReadOnlyStorage extends Fake implements FlutterSecureStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #read) return Future<String?>.value('[1234]');
    if (invocation.memberName == #write || invocation.memberName == #delete) {
      return Future<void>.error(StateError('Write failed'));
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  const storage = FlutterSecureStorage();
  setUp(
    () =>
        FlutterSecureStorage.setMockInitialValues({'profile_v1': 'untouched'}),
  );

  test('failed save and delete preserve the confirmed count', () async {
    final log = ArrivalLog(storage: _ReadOnlyStorage());
    await log.load();
    await log.checkIn();
    expect(log.error, isNotNull);
    expect(log.entries!.single.millisecondsSinceEpoch, 1234);
    await log.clear();
    expect(log.error, isNotNull);
    expect(log.entries!.single.millisecondsSinceEpoch, 1234);
    expect(log.busy, isFalse);
  });

  test(
    'manual timestamps persist newest first and do not duplicate during writes',
    () async {
      final log = ArrivalLog();
      await log.load();
      final saving = log.checkIn();
      await log.checkIn();
      await saving;
      expect(log.entries, hasLength(1));
      await log.checkIn();
      final raw = await storage.read(key: ArrivalLog.key);
      expect(
        jsonDecode(raw!),
        isA<List>().having((v) => v.length, 'timestamps', 2),
      );
      final restored = ArrivalLog();
      await restored.load();
      expect(
        restored.entries!.map((e) => e.millisecondsSinceEpoch),
        log.entries!.map((e) => e.millisecondsSinceEpoch),
      );
      expect(restored.entries!.first.isBefore(restored.entries!.last), isFalse);
      await restored.clear();
      expect(await storage.read(key: ArrivalLog.key), isNull);
      expect(await storage.read(key: 'profile_v1'), 'untouched');
    },
  );

  test('unreadable history cannot be overwritten by a check-in', () async {
    await storage.write(key: ArrivalLog.key, value: '[null]');
    final log = ArrivalLog();
    await log.load();
    expect(log.entries, isNull);
    expect(log.error, isNotNull);
    await log.checkIn();
    expect(await storage.read(key: ArrivalLog.key), '[null]');
    await storage.delete(key: ArrivalLog.key);
    await log.load();
    expect(log.entries, isEmpty);
    expect(log.error, isNull);
  });

  testWidgets('manual entry updates Home without starting SOS', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Dashboard(
            activate: () => fail('unexpected SOS'),
            authorized: true,
            testMode: false,
            setMode: null,
            contacts: () {},
            count: 1,
            tips: () {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Safe Arrivals'));
    await t.pumpAndSettle();
    await t.tap(find.text('Safe Arrivals'));
    await t.pumpAndSettle();
    expect(find.text('No check-ins yet.'), findsOneWidget);
    await t.tap(find.text('I arrived safely'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Delete check-in'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('narrow dark screen supports cancel, delete one and clear all', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await storage.write(
      key: ArrivalLog.key,
      value: '[1700000000000,1600000000000]',
    );
    final log = ArrivalLog();
    await log.load();
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
          child: ArrivalsPage(log: log),
        ),
      ),
    );
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.byTooltip('Delete check-in').first);
    await tap(find.text('Cancel'));
    expect(log.entries, hasLength(2));
    await tap(find.byTooltip('Delete check-in').first);
    await tap(find.text('Delete'));
    expect(log.entries!.single.millisecondsSinceEpoch, 1600000000000);
    await tap(find.text('Clear all'));
    await tap(find.text('Delete'));
    expect(log.entries, isEmpty);
    expect(find.text('No check-ins yet.'), findsOneWidget);
  });
}
