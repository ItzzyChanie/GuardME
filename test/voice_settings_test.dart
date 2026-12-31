import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/guardian.dart';
import 'package:guardme/main.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final brightness in Brightness.values) {
    testWidgets('Voice stays unavailable at large text in $brightness', (
      t,
    ) async {
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: 320,
                  child: GuardianPanel(settings: true),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final tiles = t
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .toList();
      expect(tiles.map((e) => (e.title! as Text).data), [
        'Voice Detection',
        'Hard Fall Detection',
        'Motion Detection',
        'Background Protection',
      ]);
      expect(tiles.first.value, isFalse);
      expect(tiles.first.onChanged, isNull);
      expect(find.byIcon(Icons.mic_none), findsOneWidget);
      expect(
        find.textContaining('Unavailable. GuardME is not listening.'),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'Home and Settings have no recording route or microphone requests',
    (t) async {
      final calls = <String>[];
      for (final name in ['guardme/diagnosticMic', 'guardme/speech']) {
        final channel = MethodChannel(name);
        final messenger = t.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }
      await t.pumpWidget(const MainApp());
      await t.pumpAndSettle();
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      for (final title in ['Settings', 'Voice Detection']) {
        await t.scrollUntilVisible(
          find.text(title),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        await t.tap(find.text(title));
        await t.pumpAndSettle();
      }
      expect(find.text('Voice Detection'), findsOneWidget);
      expect(find.text('Voice detection'), findsNothing);
      expect(find.text('Voice Recognition Diagnostics'), findsNothing);
      expect(find.text('Motion Detection'), findsOneWidget);
      expect(calls, isEmpty);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
}
