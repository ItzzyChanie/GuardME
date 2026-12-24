import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/route_comparison.dart';
import 'package:guardme/services/environment.dart';
import 'package:guardme/services/route_comparison.dart';
import 'package:guardme/services/route_model.dart';
import 'package:latlong2/latlong.dart';
import 'routing_test.dart' show start, finish, trip;

RoadRoute candidate({TravelMode mode = TravelMode.walking, int seconds = 80}) =>
    RoadRoute(
      'route-$seconds',
      'test',
      trip(mode),
      const [
        start,
        LatLng(14.0001, 121),
        LatLng(14.0003, 121),
        LatLng(14.0006, 121),
        finish,
      ],
      111,
      seconds.toDouble(),
      [],
      extras: mode == TravelMode.motorcycle
          ? const {}
          : const {
              'surface': {
                'values': [
                  [0, 1, 2],
                  [3, 4, 3],
                ],
              },
              'waytype': {
                'values': [
                  [0, 4, 1],
                  [1, 2, 2],
                ],
              },
            },
      roads: mode != TravelMode.motorcycle
          ? const []
          : const [
              {
                'from_index': 0,
                'to_index': 4,
                'road_class': 'residential',
                'surface': 'Unknown',
              },
            ],
    );

void main() {
  testWidgets('score details wrap at 320 px with large text and missing data', (
    tester,
  ) async {
    final options = RouteChoices([candidate()]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: SingleChildScrollView(
              child: SizedBox(
                width: 260,
                child: RouteComparison(
                  options: options,
                  data: (
                    rows: [
                      await analyzeRoute(options.current, null, () => false),
                    ],
                    pending: false,
                  ),
                  select: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.ensureVisible(find.text('Road data coverage'));
    await tester.tap(find.text('Road data coverage'));
    await tester.pumpAndSettle();
    expect(find.text('What shaped this estimate'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RouteComparison(
            options: options,
            data: (rows: const [null], pending: false),
            select: (_) {},
          ),
        ),
      ),
    );
    expect(find.textContaining('Safety score unavailable'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  test(
    'coverage uses length and combines adjacent gaps, excluding conflicts',
    () async {
      for (final mode in [TravelMode.walking, TravelMode.driving]) {
        final options = RouteChoices([candidate(mode: mode)]);
        final row = (await compareRoutes(options, () => false)).single!;
        expect(row.surface.fraction, closeTo(.5, .001));
        final points = options.current.points;
        expect(
          row.surface.longestGap,
          closeTo(meters(points[1], points[3]), .001),
        );
        expect(row.type.fraction, closeTo(.8, .001));
      }
    },
  );
  test(
    'motorcycle uses road class and leaves unknown surface unreported',
    () async {
      final options = RouteChoices([candidate(mode: TravelMode.motorcycle)]);
      final row = (await compareRoutes(options, () => false)).single!;
      expect(coverageLabel(row.surface), 'No data');
      expect(coverageLabel(row.type), '100%');
      expect(await compareRoutes(options, () => true), isEmpty);
    },
  );
  test(
    'missing segments and stale observations remain in the denominator',
    () async {
      final data = (await analyzeRoute(candidate(), null, () => false))!;
      data.segments.removeLast();
      data.segments.first.values['surface'] = (state: Evidence.stale, value: 3);
      final result = AttributeCoverage.measure(data, 'surface');
      expect(result.fraction, 0);
      expect(result.longestGap, closeTo(data.route.offsets.last, .01));
      expect(
        coverageLabel(const AttributeCoverage(999.9, 1000, .1)),
        '>99% · Longest gap <1 m',
      );
    },
  );
  testWidgets(
    'comparison preserves fastest until explicit selection and resets for a new trip',
    (tester) async {
      final options = RouteChoices([candidate(), candidate(seconds: 50)]);
      final rows = await Future.wait(
        options.routes.map((r) => analyzeRoute(r, null, () => false)),
      );
      Widget view(RouteChoices routes) => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RouteComparison(
              options: routes,
              data: (rows: rows, pending: false),
              select: (i) => routes.selected = i,
            ),
          ),
        ),
      );
      await tester.pumpWidget(view(options));
      await tester.tap(find.text('Compare routes'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Environmental safety estimate'),
        findsOneWidget,
      );
      expect(find.text('Rank 1'), findsOneWidget);
      expect(find.textContaining('Surface · 50%'), findsNWidgets(2));
      expect(options.selected, 1);
      await tester.ensureVisible(find.text('Select route 1'));
      await tester.tap(find.text('Select route 1'));
      expect(options.selected, 0);
      expect(options.fastest, 1);
      await tester.pumpWidget(view(RouteChoices([candidate()])));
      expect(find.text('Road data coverage'), findsOneWidget);
      expect(find.textContaining('Surface · 50%'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
