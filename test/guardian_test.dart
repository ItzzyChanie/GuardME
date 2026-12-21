import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/guardian.dart';

void main() {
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
