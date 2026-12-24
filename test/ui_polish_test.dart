import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/dashboard.dart';
import 'package:guardme/features/route_comparison.dart';
import 'package:guardme/ui.dart';
import 'package:guardme/services/environment.dart';
import 'package:guardme/services/route_model.dart';
import 'package:guardme/services/road_evidence.dart';
import 'part5e_test.dart' show candidate;

void main() {
  testWidgets('score bars and ranks follow the estimate, not the route index', (
    tester,
  ) async {
    final options = RouteChoices(
      List.generate(4, (i) => candidate(seconds: 60 + i)),
    );
    final rows = <RouteEnvironment>[];
    for (final (i, codes) in [(10, 13), (2, 8), (3, 3), (7, 3)].indexed) {
      final data = (await analyzeRoute(options.routes[i], null, () => false))!;
      for (final edge in data.segments) {
        edge.values['waytype'] = (state: Evidence.mapped, value: codes.$1);
        edge.values['surface'] = (state: Evidence.mapped, value: codes.$2);
        if (i == 3) {
          edge.local = RoadEvidence(
            Association.geographicCandidate,
            snapshot: DateTime.now().toUtc().subtract(const Duration(days: 1)),
            tags: const {'sidewalk': 'both'},
          );
        }
      }
      rows.add(data);
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RouteComparison(
              options: options,
              data: (rows: rows, pending: false),
              select: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Compare routes'));
    await tester.pumpAndSettle();
    final bars = tester
        .widgetList<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        )
        .toList();
    expect(bars.length, 5);
    expect(bars.first.color, scorePalette(10).fill);
    for (final (i, sample) in [90, 65, 40, 20].indexed) {
      expect(
        tester.widget<Text>(find.text('Rank ${i + 1}')).style!.color,
        scorePalette(sample).ink,
      );
      expect(bars[i + 1].color, scorePalette(sample).fill);
    }
    await tester.pumpWidget(const SizedBox());
  });

  test('score colors change only at the four requested boundaries', () {
    for (var n = 0; n <= 100; n++) {
      final palette = scorePalette(n);
      final expected = n <= 30
          ? red
          : n <= 50
          ? const Color(0xff805200)
          : n <= 80
          ? blue
          : green;
      expect(palette.ink, expected);
      expect(
        (palette.tint.computeLuminance() + .05) /
            (palette.ink.computeLuminance() + .05),
        greaterThanOrEqualTo(4.5),
      );
    }
    expect(scorePalette(31).fill, const Color(0xffedb100));
  });

  test(
    'tip stays stable all day and cycles across year and leap-day boundaries',
    () {
      expect(dailyTips.toSet().length, 37);
      for (final date in [
        DateTime(2026, 12, 31),
        DateTime(2028, 2, 28),
        DateTime(2028, 2, 29),
      ]) {
        final next = DateTime(date.year, date.month, date.day + 1);
        expect(
          tipForDate(date),
          tipForDate(next.subtract(const Duration(seconds: 1))),
        );
        expect(tipForDate(date), isNot(tipForDate(next)));
        expect(
          tipForDate(date),
          tipForDate(
            DateTime(date.year, date.month, date.day + dailyTips.length),
          ),
        );
      }
    },
  );

  testWidgets('visible tip refreshes at midnight and on resume', (
    tester,
  ) async {
    var now = DateTime(2026, 12, 31, 23, 59, 59);
    await tester.pumpWidget(MaterialApp(home: DailyTip(clock: () => now)));
    expect(find.text(tipForDate(now)), findsOneWidget);
    now = DateTime(2027);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(tipForDate(now)), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = DateTime(2027, 1, 5);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text(tipForDate(now)), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
