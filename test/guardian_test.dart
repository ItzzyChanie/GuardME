import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/dashboard.dart';
import 'package:guardme/features/guardian.dart';

void main() {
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
            of: find.byIcon(Icons.sensors),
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
