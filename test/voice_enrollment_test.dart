import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/guardian.dart';
import 'package:guardme/features/voice_enrollment.dart';

void main() {
  const channel = MethodChannel('guardme/enrollment');
  late List<String> calls;
  late List<String> answers;
  late String state;
  bool experiment = false;
  late bool ready;
  setUp(() {
    experiment = false;
    calls = [];
    answers = [];
    state = 'empty';
    ready = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          switch (call.method) {
            case 'status':
            case 'open':
              return {
                if (experiment)
                  'options': {'tulog': 'Tulog', 'kulong': 'Kulong'},
                if (experiment && calls.contains('exclude'))
                  'stored': ['tulog'],
                'state': state,
                'label': state == 'guided'
                    ? 'Tulong'
                    : state == 'saved' || state == 'verify'
                    ? 'Help'
                    : null,
                'choices': {
                  'help': 'Help',
                  'tulong': 'Tulong',
                  'tulungan_full': 'Tulungan nyo ako',
                },
                'ready': ready ? ['help', 'tulong'] : <String>[],
              };
            case 'exclude':
              expect(call.arguments, 'tulog');
              return 'stored';
            case 'removeExclusion':
              expect(call.arguments, 'tulog');
              return true;
            case 'record':
              return answers.removeAt(0);
            case 'confirm':
              return '1';
            case 'reject':
              return 'discarded';
            case 'save':
              state = calls.contains('confirm') ? 'guided' : 'saved';
              return true;
            case 'delete':
              state = 'empty';
              return true;
            case 'exit':
            case 'reset':
              return null;
            default:
              fail('Unexpected call');
          }
        });
  });

  Future<void> tap(WidgetTester t, String text) async {
    final target = find.text(text).last;
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<void> open(WidgetTester t, {bool large = false}) async {
    await t.pumpWidget(
      MaterialApp(
        theme: large ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(large ? 2 : 1)),
          child: child!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(child: GuardianPanel(settings: true)),
        ),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, 'Voice Enrollment');
  }

  testWidgets('separate optional rejection controls at double scale', (
    t,
  ) async {
    experiment = true;
    state = 'guided';
    await open(t, large: true);
    await tap(t, 'Test similar words');
    await tap(t, 'Record Tulog');
    expect(find.textContaining('saved for rejection'), findsOneWidget);
    await tap(t, 'Remove Tulog reference');
    await tap(t, 'Remove');
    expect(calls, contains('removeExclusion'));
    expect(calls.where(['delete', 'save', 'record'].contains), isEmpty);
  });

  testWidgets(
    'unqualified choices do not start capture at large text in dark mode',
    (t) async {
      t.view.physicalSize = const Size(320, 680);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      ready = false;
      await open(t, large: true);
      expect(find.textContaining('verification unavailable'), findsOneWidget);
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(calls, ['status', 'open']);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('retry preserves progress and explicit save refreshes Guardian', (
    t,
  ) async {
    answers = ['1', 'mismatch', 'retry', '2', '3'];
    await open(t);
    await tap(t, 'Record');
    await tap(t, 'Record');
    expect(find.text('Say the selected phrase.'), findsOneWidget);
    await tap(t, 'Record');
    expect(find.text('1 of 3 recordings'), findsOneWidget);
    expect(find.text('Say the selected phrase.'), findsNothing);
    await tap(t, 'Record');
    await tap(t, 'Record');
    expect(calls.contains('save'), isFalse);
    await tap(t, 'Save enrollment');
    expect(find.text('Help · 3 recordings saved'), findsOneWidget);
    expect(voiceStatus.value, 'Saved · Off');
    await tap(t, 'Record again');
    expect(find.text('0 of 3 recordings'), findsOneWidget);
    await tap(t, 'Cancel');
    expect(calls.contains('delete'), isFalse);
    expect(state, 'saved');
  });

  testWidgets('changing phrase requires confirmation', (t) async {
    answers = ['1'];
    await open(t);
    await tap(t, 'Record');
    await tap(t, 'Tulong');
    await tap(t, 'Help');
    await tap(t, 'Cancel');
    expect(find.text('1 of 3 recordings'), findsOneWidget);
    await tap(t, 'Tulong');
    await tap(t, 'Help');
    await tap(t, 'Discard');
    expect(find.text('0 of 3 recordings'), findsOneWidget);
    expect(calls.where((x) => x == 'reset').length, 1);
  });

  testWidgets(
    'unverified saved data stays off and deletion requires confirmation',
    (t) async {
      state = 'verify';
      await open(t);
      expect(voiceStatus.value, 'Verify · Off');
      await tap(t, 'Delete voice data');
      await tap(t, 'Cancel');
      expect(state, 'verify');
      await tap(t, 'Delete voice data');
      await tap(t, 'Delete');
      expect(state, 'empty');
      expect(voiceStatus.value, 'Not set up');
    },
  );

  testWidgets('permission refusal leaves draft empty', (t) async {
    answers = ['denied'];
    await open(t);
    await tap(t, 'Record');
    expect(find.textContaining('Allow microphone access'), findsOneWidget);
    expect(find.text('0 of 3 recordings'), findsOneWidget);
    expect(calls.contains('save'), isFalse);
  });

  testWidgets(
    'first take needs consent, retries keep earlier recordings and third saves',
    (t) async {
      answers = ['confirm', 'confirm', 'inconsistent', '2', '3'];
      await open(t);
      await tap(t, 'Record');
      expect(find.text('Did you say “Tulong”?'), findsOneWidget);
      await tap(t, 'Cancel');
      expect(find.text('0 of 3 recordings'), findsOneWidget);
      await tap(t, 'Record');
      await tap(t, 'Yes, use recording');
      await tap(t, 'Record');
      expect(find.textContaining('sound different'), findsOneWidget);
      expect(find.text('1 of 3 recordings'), findsOneWidget);
      await tap(t, 'Record');
      expect(find.text('2 of 3 recordings'), findsOneWidget);
      await tap(t, 'Record');
      expect(state, 'guided');
      expect(calls.where((v) => v == 'save').length, 1);
      expect(voiceStatus.value, 'Personal \u00b7 Off');
      expect(find.textContaining('Personal setup saved'), findsOneWidget);
    },
  );

  testWidgets('guided restart clears draft after confirmation', (t) async {
    answers = ['confirm'];
    await open(t);
    await tap(t, 'Record');
    await tap(t, 'Yes, use recording');
    await tap(t, 'Start over');
    await tap(t, 'Discard');
    expect(find.text('0 of 3 recordings'), findsOneWidget);
    expect(calls.contains('save'), isFalse);
  });
}
