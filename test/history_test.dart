import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/dashboard.dart';
import 'package:guardme/services/history.dart';
import 'package:guardme/features/more.dart';

String event(
  String id, {
  bool test = false,
  String state = 'awaiting',
  bool active = false,
  List<String> issues = const [],
  Map receipts = const {},
}) => jsonEncode({
  'id': id,
  'method': 'manual',
  'created': int.parse(id),
  'test': test,
  'state': state,
  'location': 'Unavailable',
  'countdownComplete': false,
  'issues': issues,
  'receipts': receipts,
  'active': active,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const codec = StandardMethodCodec();
  Future<void> push(String method, String? data) =>
      messenger.handlePlatformMessage(
        History.channel.name,
        codec.encodeMethodCall(MethodCall(method, data)),
        (_) {},
      );
  final delivered = event(
    '1',
    issues: ['submitted'],
    receipts: {
      '0': {'sent': -1, 'delivery': 0},
    },
  );
  test(
    'late updates during load survive an older snapshot and failures',
    () async {
      final history = History();
      final snapshot = Completer<List<String>>();
      messenger.setMockMethodCallHandler(
        History.channel,
        (_) => snapshot.future,
      );
      final ready = history.load();
      await push('changed', delivered);
      snapshot.complete([
        event('1', issues: ['submitted']),
      ]);
      await ready;
      expect(history.sent, 1);
      final failed = event(
        '2',
        issues: ['submitted'],
        receipts: {
          '0': {'sent': 16},
        },
      );
      await push('changed', failed);
      expect(
        history.find('2')!.recipients.single.describe(false),
        contains('modem error'),
      );
      expect(history.sent, 1);
      await push(
        'changed',
        event(
          '3',
          issues: ['submitted', 'submitted'],
          receipts: {
            '0': {'sent': -1},
            '1': {'sent': -1},
          },
        ),
      );
      expect(history.sent, 2);
      await push('deleted', '2');
      expect(history.sent, 2);
      messenger.setMockMethodCallHandler(
        History.channel,
        (_) async => [delivered, failed],
      );
      await history.load();
      expect(history.sent, 1);
    },
  );
  test(
    'Submission, delivery, partial, failure, cancellation and interruption',
    () {
      expect(
        EmergencyEvent(event('1', state: 'countdown')).status,
        'Interrupted',
      );
      expect(
        EmergencyEvent(event('1', state: 'cancelled')).status,
        'Cancelled',
      );
      EmergencyEvent sms(Map row, {bool active = false}) => EmergencyEvent(
        event('1', active: active, issues: ['submitted'], receipts: {'0': row}),
      );
      expect(sms({}, active: true).status, 'Pending');
      expect(sms({}).status, 'Outcome unknown');
      expect(sms({'sent': 2}).status, 'Failed');
      expect(sms({'sent': -1}).status, 'Sent · Delivery unknown');
      expect(sms({'sent': -1, 'delivery': 64}).status, 'Delivery failed');
      expect(sms({'delivery': 0}).counted, isFalse);
      expect(EmergencyEvent(delivered).status, 'Delivered');
      expect(
        EmergencyEvent(
          event(
            '1',
            issues: ['submitted', 'blocked'],
            receipts: {
              '0': {'sent': -1, 'delivery': 0},
            },
          ),
        ).status,
        'Partially delivered',
      );
    },
  );
  test(
    'Reload, duplicate callback, late delivery, test exclusion and deletion',
    () async {
      final h = History();
      messenger.setMockMethodCallHandler(
        History.channel,
        (call) async => [
          event('1', issues: ['submitted']),
          event(
            '2',
            test: true,
            issues: ['submitted'],
            receipts: {
              '0': {'sent': -1},
            },
          ),
        ],
      );
      await h.load();
      expect(h.sent, 0);
      await push('changed', delivered);
      await push('changed', delivered);
      expect(h.sent, 1);
      expect(h.events.map((e) => e.id), ['2', '1']);
      await push('deleted', '1');
      expect(h.sent, 0);
      await push('deleted', null);
      expect(h.events, isEmpty);
    },
  );
  testWidgets(
    'Home icons, empty state, View All, live card, details and confirmation',
    (tester) async {
      messenger.setMockMethodCallHandler(History.channel, (call) async => []);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Dashboard(
              activate: () {},
              authorized: false,
              testMode: false,
              setMode: null,
              contacts: () {},
              count: 0,
              tips: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.report_outlined), findsNothing);
      expect(find.text('Danger Reported'), findsNothing);
      expect(find.text('Safe Arrivals'), findsOneWidget);
      expect(find.text('Alerts Sent'), findsOneWidget);
      for (final icon in [
        Icons.check_circle_outline,
        Icons.send_outlined,
        Icons.info_outline,
      ]) {
        expect(find.byIcon(icon), findsOneWidget);
      }
      expect(find.text('No emergency alerts yet'), findsOneWidget);
      await tester.ensureVisible(find.text('View All'));
      await tester.tap(find.text('View All'));
      await tester.pumpAndSettle();
      await push('changed', delivered);
      await tester.pump();
      expect(find.byIcon(Icons.warning_amber), findsOneWidget);
      await tester.tap(find.text('Manual SOS'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Recipient 1'), findsOneWidget);
      await tester.tap(find.text('Delete event'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(History.instance.sent, 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.setSurfaceSize(const Size(390, 790));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      messenger.setMockMethodCallHandler(
        History.channel,
        (call) async => List.generate(
          10000,
          (i) => event(
            '$i',
            issues: ['submitted'],
            receipts: {
              '0': {'sent': -1},
            },
          ),
        ),
      );
      await History.instance.load();
      await tester.pumpAndSettle();
      expect(find.text('10000'), findsOneWidget);
      expect(find.text('Manual SOS'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Widget help has no launcher side effect', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SosWidgetSettings())),
    );
    await tester.tap(find.text('See how it works'));
    await tester.pumpAndSettle();
    expect(find.textContaining('continuous accelerometer'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Add SOS Widget'), findsOneWidget);
  });
}
