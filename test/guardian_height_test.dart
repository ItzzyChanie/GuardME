import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/guardian.dart';

void main() {
  for (final dark in [false, true]) {
    for (final (width, scale, columns) in [
      (320.0, 1.0, 4),
      (360.0, 1.0, 4),
      (412.0, 1.4, 4),
      (320.0, 1.6, 2),
      (280.0, 2.0, 1),
    ]) {
      testWidgets(
        'Guardian equal backgrounds dark=$dark width=$width scale=$scale',
        (t) async {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          var status = 'Off';
          t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel('guardme/motion'),
            (c) async => {
              'available': status != 'Unavailable',
              'motion': status != 'Off',
              'active': status == 'Monitoring - Test',
              'background': status == 'Monitoring - Test',
              'service': status == 'Monitoring - Test',
              'fallStatus': status,
              'fall': status != 'Off',
            },
          );
          await t.pumpWidget(
            MaterialApp(
              theme: dark ? ThemeData.dark() : ThemeData.light(),
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: SizedBox(width: width, child: const GuardianPanel()),
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          for (status in [
            'Off',
            'Monitoring - Test',
            'Paused',
            'Unavailable',
            'SOS in progress',
          ]) {
            await t.pump(const Duration(seconds: 1));
            await t.pumpAndSettle();
            final icons = [
              Icons.shield_outlined,
              Icons.mic_none,
              Icons.sensors,
              Icons.personal_injury_outlined,
            ];
            final rects = icons
                .map(
                  (i) => t.getRect(
                    find
                        .ancestor(
                          of: find.byIcon(i),
                          matching: find.byType(Container),
                        )
                        .first,
                  ),
                )
                .toList();
            expect(rects.map((r) => r.top).toSet().length, 4 ~/ columns);
            for (var i = 0; i < 4; i++) {
              final first = i - i % columns;
              expect(rects[i].top, closeTo(rects[first].top, .01));
              expect(rects[i].bottom, closeTo(rects[first].bottom, .01));
              expect(
                t.getCenter(find.byIcon(icons[i])).dy,
                closeTo(t.getCenter(find.byIcon(icons[first])).dy, .01),
              );
            }
            expect(find.text(status), findsWidgets);
            expect(t.takeException(), isNull);
          }
          await t.pumpWidget(const SizedBox());
        },
      );
    }
  }
}
