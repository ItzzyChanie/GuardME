import 'package:guardme/services/safety_services.dart';
import 'package:guardme/services/sos_coordinator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/main.dart';
import 'package:guardme/features/profile.dart';
import 'package:guardme/features/guides.dart';
import 'package:guardme/features/sos/sos_sheet.dart';
import 'package:guardme/ui.dart';

void main() {
  void expectCenteredCountdown(WidgetTester t, String value) {
    final sheet = t.getRect(find.byType(SosSheet));
    final digit = t.getRect(find.text(value));
    final button = t.getRect(find.widgetWithText(FilledButton, 'Cancel SOS'));
    expect(digit.bottom, lessThan(button.top));
    expect((digit.top + button.bottom) / 2, closeTo(sheet.center.dy, 2));
    expect(digit.center.dx, closeTo(sheet.center.dx, 1));
    expect(button.center.dx, closeTo(sheet.center.dx, 1));
  }

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  Future<void> tap(WidgetTester t, Finder target) async {
    await t.ensureVisible(target.first);
    await t.pumpAndSettle();
    await t.tap(target.first);
    await t.pumpAndSettle();
  }

  testWidgets('Profile persists, clears and rejects invalid email', (t) async {
    await t.pumpWidget(const MainApp());
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('Profile'));
    await t.enterText(find.byType(TextFormField).first, 'Ana');
    await t.enterText(find.byType(TextFormField).last, 'oops');
    await tap(t, find.text('Save profile'));
    expect(find.text('Enter a valid email'), findsOneWidget);
    await t.enterText(find.byType(TextFormField).last, '');
    await tap(t, find.text('Save profile'));
    profile.value = {};
    await loadPersonal();
    expect(profile.value['name'], 'Ana');
    await tap(t, find.text('More'));
    await tap(t, find.text('Ana'));
    await tap(t, find.text('Clear all fields and photo'));
    await tap(t, find.text('Save profile'));
    await loadPersonal();
    expect(profile.value, isEmpty);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Home has no voice activation button', (t) async {
    await t.pumpWidget(const MainApp());
    await t.pumpAndSettle();
    expect(find.text('Voice SOS'), findsNothing);
    expect(find.text('SOS'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  test('All guides have matching bilingual steps and online sources', () {
    expect(GuidePage.articles.length, 13);
    for (final entry in GuidePage.articles.entries) {
      expect(entry.value.$2.length, entry.value.$3.length);
      expect(GuidePage.sources[entry.key], isNotEmpty);
      for (final link in GuidePage.sources[entry.key]!) {
        final url = Uri.parse(link.$2);
        expect(url.scheme, 'https');
        expect(url.host, isNotEmpty);
      }
    }
  });
  testWidgets('Every offline guide opens a separate page and returns', (
    t,
  ) async {
    await t.pumpWidget(const MainApp());
    await t.pumpAndSettle();
    await tap(t, find.text('Tips'));
    for (final title in GuidePage.articles.keys) {
      final scroll = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text(title), 200, scrollable: scroll);
      await tap(
        t,
        title == 'Typhoon Readiness'
            ? find.text('Read Guide')
            : title.startsWith('Jeepney')
            ? find.text('Read Guide').last
            : find.text(title),
      );
      expect(find.byType(GuardNavigation), findsNothing);
      expect(find.text(title), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
    }
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Narrow screen, large type, simulated hotline and notification links',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(const MainApp());
      await t.pumpAndSettle();
      await tap(t, find.text('SOS'));
      expect(find.text('Cancel SOS').hitTestable(), findsOneWidget);
      expectCenteredCountdown(t, '3');
      await tap(t, find.text('Cancel SOS'));
      const motion = MethodChannel('guardme/motion');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        motion,
        (call) async => {'available': true, 'motion': false},
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          motion,
          null,
        ),
      );
      await tap(t, find.byTooltip('Notifications'));
      await tap(t, find.text('Add a trusted contact'));
      await t.scrollUntilVisible(
        find.byType(TextField),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.enterText(find.byType(TextField), '143');
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Test call 143'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(t, find.text('Test call 143'));
      expect(find.textContaining('Dialer simulated'), findsOneWidget);
      await tap(t, find.text('Tips'));
      await tap(t, find.text('More'));
      await t.scrollUntilVisible(
        find.text('Settings'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(t, find.text('Settings'));
      await t.scrollUntilVisible(
        find.text('Automatic Emergency SMS'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pump(const Duration(seconds: 4));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Shakes above More and Settings, immediate retry, saved timer, SMS disabled',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      const storage = SafetyStorage();
      await t.pumpWidget(const MainApp());
      await t.pumpAndSettle();
      Future<void> shake() async {
        t.binding.defaultBinaryMessenger.handlePlatformMessage(
          shakeChannel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('shake'),
          ),
          (_) {},
        );
        await t.pumpAndSettle();
        expect(find.text('Shake detected'), findsOneWidget);
      }

      await tap(t, find.text('More'));
      await shake();
      await tap(t, find.text('Cancel SOS'));
      await shake();
      await tap(t, find.text('Cancel SOS'));
      await tap(t, find.text('Settings'));
      await t.scrollUntilVisible(
        find.text('SOS Countdown Timer'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(t, find.text('SOS Countdown Timer'));
      await tap(t, find.text('10 seconds'));
      expect((await storage.read()).countdownSeconds, 10);
      await shake();
      expect(find.text('10'), findsOneWidget);
      expectCenteredCountdown(t, '10');
      await t.pump(const Duration(seconds: 9));
      expect(find.text('1'), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(
        find.text('Automatic Emergency SMS is off. No SMS sent.'),
        findsOneWidget,
      );
      await tap(t, find.text('Close SOS'));
      expect(find.text('Settings'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final seconds in [3, 5, 10]) {
    testWidgets(
      'Timer stays active until $seconds seconds for all entry points',
      (t) async {
        final settings = SafetySettings(countdownSeconds: seconds);
        final contact = TrustedContact(name: 'Example', phone: '+12025550101');
        expect(
          settings
              .upsert(contact)
              .remove(contact.id)
              .configure(testMode: true)
              .countdownSeconds,
          seconds,
        );
        for (final trigger in [
          SosTrigger.manual,
          SosTrigger.shake,
          SosTrigger.quickSettings,
          SosTrigger.homeScreenWidget,
        ]) {
          final sos = SosCoordinator(
            contacts: const [],
            readSettings: () async => settings,
            trigger: trigger,
            countdownSeconds: seconds,
          )..start();
          await t.pump(Duration(milliseconds: seconds * 1000 - 1));
          expect(sos.remaining, 1);
          expect(sos.state, SosState.countdown);
          await t.pump(const Duration(milliseconds: 1));
          expect(
            sos.state,
            trigger == SosTrigger.shake
                ? SosState.disabled
                : SosState.noContacts,
          );
          sos.dispose();
        }
      },
    );
  }
}
