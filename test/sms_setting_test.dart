import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/sms_setting.dart';
import 'package:guardme/services/safety_services.dart';
import 'package:guardme/services/sos_coordinator.dart';

void main() {
  for (final scenario in [
    'draft',
    'denied',
    'removed',
    'simulation',
    'cancel',
    'unavailable',
  ]) {
    testWidgets('Test SMS $scenario', (t) async {
      var settings = SafetySettings(
        testMode: scenario == 'simulation',
        smsAuthorized: true,
        contacts: [
          TrustedContact(name: 'Alice', phone: '+12025550101'),
          TrustedContact(name: 'Invalid', phone: '0'),
        ],
      );
      var granted = true;
      final messenger = t.binding.defaultBinaryMessenger;
      final drafts = <MethodCall>[];
      messenger.setMockMethodCallHandler(smsChannel, (call) async {
        expect(call.method, 'check');
        return {
          'permission': granted ? 'granted' : 'denied',
          'service': 'ready',
        };
      });
      messenger.setMockMethodCallHandler(
        const MethodChannel('guardme/communication'),
        (call) async {
          drafts.add(call);
          return scenario != 'unavailable';
        },
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SmsSetting(settings: () => settings, save: (_) async {}),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Send Test SMS'));
      await t.pumpAndSettle();
      expect(drafts, isEmpty);
      if (scenario == 'simulation') {
        expect(find.textContaining('Alice'), findsNothing);
        return;
      }
      expect(find.textContaining('Invalid'), findsNothing);
      await t.tap(find.textContaining('Alice'));
      await t.pumpAndSettle();
      expect(drafts, isEmpty);
      expect(find.textContaining('balance'), findsOneWidget);
      if (scenario == 'denied') granted = false;
      if (scenario == 'removed') {
        settings = const SafetySettings(testMode: false, smsAuthorized: true);
      }
      final confirm = find.text(
        scenario == 'cancel' ? 'Cancel' : 'Open Messages',
      );
      await t.tap(confirm);
      if (scenario == 'draft') await t.tap(confirm, warnIfMissed: false);
      await t.pumpAndSettle();
      if (scenario == 'draft' || scenario == 'unavailable') {
        expect(drafts.single.method, 'sms');
        expect(drafts.single.arguments['body'], contains('No emergency'));
        expect(
          find.textContaining(
            scenario == 'draft' ? 'delivery unknown' : 'Could not open',
          ),
          findsOneWidget,
        );
      } else {
        expect(drafts, isEmpty);
      }
    });
  }
}
