import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/environment_sheet.dart';
import 'package:guardme/services/facilities.dart';
import 'package:latlong2/latlong.dart';

void main() {
  testWidgets(
    'sheet snaps, leaves map interactive, and returns to the top after scrolling',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps++,
                  ),
                ),
                Positioned.fill(
                  top: 82,
                  bottom: 12,
                  left: 16,
                  right: 16,
                  child: EnvironmentSheet(
                    initialHeight: 300,
                    builder: (toggle, expand) => Column(
                      children: [
                        TextButton(
                          onPressed: toggle,
                          child: const Text('Summary'),
                        ),
                        const SizedBox(height: 700),
                        const Text('Breakdown'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final handle = find.byKey(const ValueKey('environment-handle'));
      final sheet = find.byKey(const ValueKey('environment-panel'));
      double height() => tester.getSize(sheet).height;
      expect(height(), closeTo(300, 1));
      await tester.tapAt(const Offset(100, 140));
      expect(taps, 1);
      await tester.drag(handle, const Offset(0, -195));
      await tester.pumpAndSettle();
      expect(height(), closeTo(506, 1));
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -430),
      );
      await tester.pumpAndSettle();
      expect(find.text('Breakdown').hitTestable(), findsOneWidget);
      await tester.tap(handle);
      await tester.pumpAndSettle();
      expect(height(), lessThan(140));
      expect(find.text('Summary').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Summary'));
      await tester.pumpAndSettle();
      expect(height(), closeTo(300, 1));
      await tester.drag(handle, const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(height(), lessThan(140));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'only a fresh assistance page opens the nearest returned facility',
    (tester) async {
      const center = LatLng(14, 121);
      const near = Facility(
        'a',
        LatLng(14.0002, 121),
        Kind.clinic,
        'Clinic A',
        null,
        null,
        null,
      );
      const other = Facility(
        'b',
        LatLng(14.001, 121),
        Kind.hospital,
        'Hospital B',
        null,
        null,
        null,
      );
      Facility? opened;
      var searches = 0;
      Future<void> show(PlaceGroup group, Duration age) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AssistanceShortcut(
              sample: PlaceSample(
                center,
                1000,
                group,
                DateTime.now().subtract(age),
                const [other, near],
                10,
                false,
              ),
              browse: () => searches++,
              open: (_, place) => opened = place,
            ),
          ),
        ),
      );
      await show(PlaceGroup.assistance, Duration.zero);
      expect(find.text('Hospital B'), findsNothing);
      expect(
        find.textContaining('straight-line from search center'),
        findsOneWidget,
      );
      expect(opened, isNull);
      await tester.tap(find.text('Clinic A'));
      expect(opened, same(near));
      expect(searches, 0);
      await show(PlaceGroup.public, Duration.zero);
      expect(find.text('Clinic A'), findsNothing);
      await show(PlaceGroup.assistance, PlaceSample.lifetime);
      expect(find.text('Clinic A'), findsNothing);
      await tester.tap(find.text('Nearby facilities'));
      expect(searches, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
