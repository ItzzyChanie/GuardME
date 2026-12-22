import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/more.dart';
import 'package:guardme/features/sos/sos_sheet.dart';

void main() {
  for (final supported in [true, false]) {
    testWidgets('Add SOS Widget handles launcher pinning $supported', (
      tester,
    ) async {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        tileChannel,
        (call) async {
          calls.add(call.method);
          return supported;
        },
      );
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SosWidgetSettings())),
      );
      expect(calls, isEmpty);
      await tester.tap(find.text('Add SOS Widget'));
      await tester.pumpAndSettle();
      expect(calls, ['pinWidget']);
      expect(
        find.text('Add GuardME SOS manually'),
        supported ? findsNothing : findsOneWidget,
      );
    });
  }
}
