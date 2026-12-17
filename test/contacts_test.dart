import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/main.dart';
import 'package:guardme/services/safety_services.dart';

class _FailingStorage extends SafetyStorage {
  int attempts = 0;
  @override
  Future<SafetySettings> read() async => const SafetySettings();
  @override
  Future<void> write(SafetySettings settings) async {
    attempts++;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    throw Exception();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storage = SafetyStorage();
  const key = 'safety_settings_v1';
  const local = '0917 000-1234';
  const canonical = '+639170001234';
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('edit, exclude, cancel removal and remove the last contact', (
    tester,
  ) async {
    final original = TrustedContact(name: 'Example', phone: canonical);
    await storage.write(SafetySettings(contacts: [original]));
    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Contacts'));
    await tap(find.byTooltip('Edit Example'));
    await tester.enterText(find.byType(TextFormField).first, 'Edited');
    await tap(find.text('Include in SOS'));
    await tap(find.text('Save'));
    final edited = await storage.read();
    expect(edited.contacts.single.id, original.id);
    expect(edited.recipients, isEmpty);
    await tap(find.byTooltip('Remove Edited'));
    await tap(find.text('Cancel'));
    expect((await storage.read()).contacts, hasLength(1));
    await tap(find.byTooltip('Remove Edited'));
    await tap(find.text('Remove'));
    expect((await storage.read()).contacts, isEmpty);
    // ensureVisible scrolled the remove button to the top of the viewport.
    await tester.drag(find.byType(ListView), const Offset(0, 800));
    await tester.pumpAndSettle();
    expect(find.textContaining('No trusted contacts yet'), findsOneWidget);
  });

  test('Philippine formats, international syntax and unsafe inputs', () {
    for (final input in [local, canonical, '63 (917) 000 1234']) {
      expect(TrustedContact.normalizePhone(input), canonical);
    }
    expect(TrustedContact.normalizePhone('+1 202-555-0100'), '+12025550100');
    for (final bad in [
      '',
      ' ',
      '123',
      '01234',
      '0123456',
      '0123456789',
      '9170001234',
      '0917000123',
      '091700012345',
      '63917000123',
      '+63917000123',
      '09170000',
      '+6391234567890',
      '0000000',
      '123#4567',
      '1234567;8',
      '+01234567',
      '1' * 49,
    ]) {
      expect(TrustedContact.normalizePhone(bad), isNull);
    }
  });

  test('migrate v1 once and preserve identity, selection and mode', () async {
    FlutterSecureStorage.setMockInitialValues({
      key: jsonEncode({
        'testMode': false,
        'contacts': [
          {'name': 'Example', 'phone': local, 'selected': false},
        ],
      }),
    });
    final settings = await storage.read();
    final contact = settings.contacts.single;
    expect(contact.phone, canonical);
    expect(settings.testMode, isFalse);
    expect(settings.recipients, isEmpty);
    expect((await storage.read()).contacts.single.toJson(), contact.toJson());
    expect(
      () =>
          settings.upsert(TrustedContact(name: 'Duplicate', phone: canonical)),
      throwsA(isA<DuplicatePhone>()),
    );
    final edited = settings.upsert(
      TrustedContact(id: contact.id, name: 'Changed', phone: canonical),
    );
    await storage.write(edited);
    final restored = await storage.read();
    expect(restored.recipients.single.name, 'Changed');
    expect(restored.contacts.single.id, contact.id);
    await storage.write(restored.remove(contact.id));
    expect((await storage.read()).contacts, isEmpty);
  });

  test('legacy conflicts are repairable and excluded from SOS', () {
    final first = TrustedContact(name: 'A', phone: local);
    final second = TrustedContact(name: 'B', phone: canonical);
    final settings = SafetySettings(
      contacts: [
        first,
        second,
        TrustedContact(name: 'C', phone: '123'),
      ],
    );
    expect(settings.recipients, isEmpty);
    expect(settings.remove(second.id).recipients.single.id, first.id);
  });

  test('failed decode does not overwrite storage', () async {
    const raw = '{"testMode":true,"contacts":[null]}';
    FlutterSecureStorage.setMockInitialValues({key: raw});
    await expectLater(storage.read(), throwsA(anything));
    expect(await const FlutterSecureStorage().read(key: key), raw);
  });

  testWidgets('failed save remains editable and rapid taps write once', (
    tester,
  ) async {
    final failing = _FailingStorage();
    await tester.pumpWidget(MainApp(storage: failing));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add New'));
    await tester.pumpAndSettle();
    final phone = find.byType(TextFormField).last;
    for (final short in ['01234', '0123456789', '0917000123']) {
      await tester.enterText(phone, short);
      await tester.pumpAndSettle();
      expect(find.textContaining('Use 11 digits'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
            .onPressed,
        isNull,
      );
      expect(failing.attempts, 0);
    }
    await tester.enterText(phone, local);
    await tester.pumpAndSettle();
    expect(find.textContaining('Use 11 digits'), findsNothing);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Example');
    await tester.enterText(find.byType(TextFormField).last, local);
    await tester.tap(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(failing.attempts, 1);
    expect(find.text('Could not save the contact. Try again.'), findsOneWidget);
    expect(find.text('Example'), findsOneWidget);
  });
}
