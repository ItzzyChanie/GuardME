import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/guardian.dart';
import 'package:guardme/features/voice_test.dart';

void main() {
  const channel = MethodChannel('guardme/voiceTest');
  late String state;
  late String profile;
  late List<String> calls;
  setUp(() {
    state = 'inactive';
    profile = 'guided';
    calls = [];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'start') state = 'starting';
      if (call.method == 'stop') state = 'inactive';
      if (call.method == 'policy' && call.arguments == false) state = 'paused';
      return state;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('guardme/enrollment'),
      (call) async => {'state': profile},
    );
  });

  Future<void> panel(WidgetTester t, {bool settings = true}) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: GuardianPanel(settings: settings)),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  SwitchListTile tile(WidgetTester t) =>
      t.widget<SwitchListTile>(find.byType(SwitchListTile).first);

  testWidgets('Debug builds require Test Mode and never start automatically', (
    t,
  ) async {
    await voiceTest.policy(false);
    await panel(t);
    expect(tile(t).onChanged, isNull);
    await voiceTest.toggle(true);
    expect(calls.contains('start'), isFalse);
    await voiceTest.policy(true);
    await t.pumpAndSettle();
    expect(tile(t).onChanged, isNotNull);
    expect(tile(t).value, isFalse);
  });

  testWidgets('starting, active and disabled states use native response', (
    t,
  ) async {
    await voiceTest.policy(true);
    await panel(t);
    await t.tap(find.text('Voice Detection'));
    await t.pumpAndSettle();
    expect(find.textContaining('Starting'), findsOneWidget);
    expect(voiceTest.listening, isFalse);
    state = 'listening';
    await voiceTest.refresh();
    await t.pumpAndSettle();
    expect(tile(t).value, isTrue);
    expect(find.textContaining('Listening'), findsOneWidget);
    await t.tap(find.text('Voice Detection'));
    await t.pumpAndSettle();
    expect(tile(t).value, isFalse);
    expect(calls.where((v) => v == 'start').length, 1);
    expect(calls.contains('stop'), isTrue);
  });

  testWidgets('Guardian respects interruption and mode changes', (t) async {
    await voiceTest.policy(true);
    state = 'listening';
    await panel(t, settings: false);
    expect(find.textContaining('Listening'), findsOneWidget);
    state = 'paused';
    await voiceTest.refresh();
    await t.pumpAndSettle();
    expect(find.text('Paused'), findsOneWidget);
    await voiceTest.policy(false);
    expect(voiceTest.listening, isFalse);
    expect(calls.contains('start'), isFalse);
  });

  testWidgets('missing enrollment and permission guidance', (t) async {
    await voiceTest.policy(true);
    profile = 'empty';
    await panel(t);
    expect(tile(t).onChanged, isNull);
    expect(find.textContaining('Setup required'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    profile = 'guided';
    state = 'permission';
    await panel(t);
    expect(find.textContaining('Permission required'), findsOneWidget);
    expect(tile(t).value, isFalse);
  });
}
