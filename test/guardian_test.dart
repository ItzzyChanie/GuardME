import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/dashboard.dart';
import 'package:guardme/features/guardian.dart';

void main() {
  testWidgets(
    'SMS check coalesces resume, ignores stale and reports unavailable',
    (t) async {
      const sms = MethodChannel('guardme/emergency_sms');
      final messenger = t.binding.defaultBinaryMessenger;
      final pending = Completer<Map<String, dynamic>>();
      var calls = 0;
      messenger.setMockMethodCallHandler(sms, (call) async {
        expect(call.method, 'check');
        calls++;
        if (calls == 1) return pending.future;
        if (calls == 2) return {'permission': 'denied', 'service': 'sim'};
        return {};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(sms, null));
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: SmsReadiness())),
      );
      await t.pump();
      expect(find.textContaining('Checking SMS'), findsOneWidget);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(calls, 1);
      pending.complete({'permission': 'granted', 'service': 'ready'});
      await t.pumpAndSettle();
      expect(find.textContaining('SMS permission unavailable'), findsOneWidget);
      await t.tap(find.byIcon(Icons.refresh));
      await t.pumpAndSettle();
      expect(calls, 3);
      expect(find.textContaining('status unavailable'), findsOneWidget);
      expect(
        smsReadiness({'permission': 'granted', 'service': 'ready'}),
        contains('Coverage unknown'),
      );
      expect(
        smsReadiness({'service': 'ready', 'simSlot': 2, 'carrier': 'Example'}),
        contains('SIM 2 · Example · Coverage unknown'),
      );
      expect(
        smsReadiness({'service': 'ready', 'simSlot': -1}),
        contains('slot unknown'),
      );
      expect(
        smsReadiness({'service': 'radio', 'carrier': 'Example'}),
        isNot(contains('Example')),
      );
      expect(smsReadiness({}), contains('unknown'));
    },
  );
  testWidgets(
    'Blocked notifications and settings navigation do not claim protection',
    (t) async {
      const motion = MethodChannel('guardme/motion');
      final messenger = t.binding.defaultBinaryMessenger;
      bool allowed = false;
      int enables = 0;
      messenger.setMockMethodCallHandler(motion, (call) async {
        if (call.method == 'batterySettings') return false;
        if (call.method == 'notificationPermission') return allowed;
        if (call.method == 'background') enables++;
        return {
          'available': true,
          'motion': true,
          'background': enables > 0,
          'service': true,
          'active': true,
          'notifications': allowed,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(motion, null));
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: GuardianPanel(settings: true)),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Background Protection'));
      await t.pumpAndSettle();
      expect(enables, 0);
      expect(find.text('Monitoring in background'), findsNothing);
      expect(
        find.textContaining('Allow notifications for Motion'),
        findsOneWidget,
      );
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      allowed = true;
      await t.tap(find.text('Background Protection'));
      await t.pumpAndSettle();
      expect(enables, 1);
      expect(find.text('Monitoring in background'), findsOneWidget);
      allowed = false;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('Monitoring in background'), findsNothing);
      await t.tap(find.text('Background monitoring and privacy'));
      await t.pumpAndSettle();
      final button = find.text('Open Android app settings');
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.textContaining('Open Settings →'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Inactive badge aligns to the rightmost Guardian tile', (
    t,
  ) async {
    const motion = MethodChannel('guardme/motion');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      motion,
      (_) async => {'available': true},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(motion, null));
    for (final width in [320.0, 412.0]) {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(width: width, child: const GuardianPanel()),
          ),
        ),
      );
      await t.pumpAndSettle();
      final pill = find
          .ancestor(of: find.text('Inactive'), matching: find.byType(Container))
          .first;
      final tile = find
          .ancestor(
            of: find.byIcon(Icons.personal_injury_outlined),
            matching: find.byType(Container),
          )
          .first;
      expect(t.getTopRight(pill).dx, closeTo(t.getTopRight(tile).dx, 1));
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Guardian wraps with large text in light and dark', (t) async {
    for (final mode in Brightness.values) {
      for (final width in [280.0, 320.0, 412.0]) {
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: mode),
            home: Scaffold(
              body: SingleChildScrollView(
                child: MediaQuery(
                  data: MediaQueryData(
                    textScaler: TextScaler.linear(2),
                    disableAnimations: true,
                  ),
                  child: SizedBox(width: width, child: const GuardianPanel()),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.byIcon(Icons.sensors), findsOneWidget);
        expect(find.text('Unavailable'), findsWidgets);
      }
    }
    await t.pumpWidget(const SizedBox());
  });
  for (final dark in [false, true]) {
    testWidgets('Vivo compact Guardian and full arrow travel dark=$dark', (
      t,
    ) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.runAsync(() async {
        final fonts = FontLoader('Plus Jakarta Sans')
          ..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'));
        await fonts.load();
      });
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 2.75;
      addTearDown(t.view.reset);
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('guardme/emergency_sms'),
        (call) async => {
          'service': 'ready',
          'permission': 'granted',
          'simSlot': 1,
          'carrier': 'TNT',
        },
      );
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            fontFamily: 'Plus Jakarta Sans',
            brightness: dark ? Brightness.dark : Brightness.light,
          ),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.only(top: 96, bottom: 120),
              child: Dashboard(
                activate: () {},
                authorized: true,
                testMode: true,
                setMode: null,
                contacts: () {},
                count: 1,
                tips: () {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final arrow = find.byTooltip('Scroll to Safety Analytics');
      final guardian = t.getRect(find.byType(GuardianPanel));
      final sos = t.getRect(find.text('SOS'));
      expect(guardian.height, lessThan(154));
      expect(sos.top, greaterThan(guardian.bottom));
      expect(find.text('SOS').hitTestable(), findsOneWidget);
      final viewport = t.getRect(find.byType(SingleChildScrollView).first);
      await t.pump(const Duration(milliseconds: 1500));
      for (int i = 0; i <= 16; i++) {
        final rect = t.getRect(arrow);
        expect(rect.top, greaterThan(sos.bottom));
        expect(rect.bottom, lessThanOrEqualTo(viewport.bottom));
        expect(arrow.hitTestable(), findsOneWidget);
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('Home arrow bounces and scrolls to Safety Analytics', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.binding.setSurfaceSize(const Size(390, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Dashboard(
            activate: () {},
            authorized: false,
            testMode: true,
            setMode: null,
            contacts: () {},
            count: 1,
            tips: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final arrow = find.byTooltip('Scroll to Safety Analytics');
    final analytics = find.text('Safety Analytics');
    final resting = tester.getCenter(arrow).dy;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getCenter(arrow).dy, closeTo(resting, 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getCenter(arrow).dy, greaterThan(resting));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getCenter(arrow).dy, closeTo(resting, 1));
    if (arrow.hitTestable().evaluate().isEmpty) {
      await Scrollable.ensureVisible(tester.element(arrow), alignment: .8);
      await tester.pump();
    }
    final before = tester.getTopLeft(analytics).dy;
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(analytics).dy, lessThan(before));
    expect(analytics.hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Home distinguishes stored consent from recent sensor callbacks',
    (tester) async {
      const channel = MethodChannel('guardme/motion');
      var active = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async => {
          'motion': true,
          'available': true,
          'background': true,
          'service': active,
          'active': active,
          'count': 100,
          'hz': 50.0,
          'magnitude': 9.81,
          'stalls': 1,
        },
      );
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: GuardianPanel())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Waiting'), findsNWidgets(2));
      expect(find.text('Background monitoring inactive'), findsOneWidget);
      active = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Monitoring'), findsOneWidget);
      expect(find.text('On'), findsNWidgets(2));
      expect(find.textContaining('Sensor delay'), findsOneWidget);
      expect(find.byIcon(Icons.shield_outlined), findsOneWidget);
      expect(find.byIcon(Icons.mic_none), findsOneWidget);
      expect(find.byIcon(Icons.sensors), findsOneWidget);
      expect(find.textContaining('samples'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
