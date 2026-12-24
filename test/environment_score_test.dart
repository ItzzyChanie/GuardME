import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/services/environment.dart';
import 'package:guardme/services/environment_score.dart';
import 'package:guardme/services/facilities.dart';
import 'package:guardme/services/road_evidence.dart';
import 'package:guardme/services/route_model.dart';
import 'part5e_test.dart' show candidate;
import 'routing_test.dart' show start;

void main() {
  final noon = DateTime.utc(2026, 12, 23, 4);
  final night = DateTime.utc(2026, 12, 23, 15);
  Future<RouteEnvironment> example([
    TravelMode mode = TravelMode.walking,
  ]) async => (await analyzeRoute(candidate(mode: mode), null, () => false))!;

  test(
    'unknown conditions are neutral, explicit lighting only applies at night',
    () async {
      final data = await example();
      final day = estimateEnvironment(data, [], noon);
      final dark = estimateEnvironment(data, [], night);
      expect(day.period, 'Day');
      expect(dark.period, 'Night');
      expect(dark.points, day.points);
      expect(dark.support, lessThan(day.support));
      expect(dark.effects.containsKey('Mapped sidewalk'), isFalse);
      for (final edge in data.segments) {
        edge.local = RoadEvidence(
          Association.geographicCandidate,
          snapshot: noon,
          tags: const {'lit': 'no'},
        );
      }
      expect(estimateEnvironment(data, [], noon).points, day.points);
      expect(
        estimateEnvironment(data, [], night).points,
        lessThan(dark.points!),
      );
      for (final edge in data.segments) {
        edge.local = RoadEvidence(
          Association.geographicCandidate,
          snapshot: noon,
          tags: const {'lit': 'yes', 'sidewalk': 'both'},
        );
      }
      expect(
        estimateEnvironment(data, [], night).points,
        greaterThan(dark.points!),
      );
      expect(
        estimateEnvironment(
          data,
          [],
          night.add(const Duration(days: 91)),
        ).points,
        dark.points,
      );
    },
  );

  test(
    'only fresh nearby samples affect the estimate and repeated listings do not stack',
    () async {
      final data = await example();
      const f = Facility('id', start, Kind.hospital, 'Test', null, null, null);
      PlaceSample page(DateTime time, PlaceGroup group) =>
          PlaceSample(start, 1000, group, time, [f], 10, false);
      final base = estimateEnvironment(data, [], noon);
      final hit = page(noon, PlaceGroup.assistance);
      final nearby = estimateEnvironment(data, [hit], noon);
      expect(nearby.points, greaterThan(base.points!));
      expect(nearby.support, greaterThan(base.support));
      expect(estimateEnvironment(data, [hit, hit], noon).points, nearby.points);
      expect(
        estimateEnvironment(data, [
          hit,
        ], noon.add(const Duration(minutes: 15))).points,
        base.points,
      );
      double publicImpact(DateTime at) => estimateEnvironment(data, [
        page(at, PlaceGroup.public),
      ], at).effects['Public places']!;
      expect(publicImpact(night), closeTo(publicImpact(noon) / 2, .001));
    },
  );

  test(
    'mode profiles differ, insufficient evidence cannot earn a rank',
    () async {
      final data = await example();
      final walk = estimateEnvironment(data, [], noon);
      final drive = estimateEnvironment(
        await example(TravelMode.driving),
        [],
        noon,
      );
      expect(walk.points, isNot(drive.points));
      final bike = await example(TravelMode.motorcycle);
      for (final edge in bike.segments) {
        edge.values['surface'] = (
          state: Evidence.mapped,
          value: 'paved_smooth',
        );
      }
      expect(
        estimateEnvironment(bike, [], noon).points,
        inInclusiveRange(0, 100),
      );
      for (final edge in data.segments) {
        edge.values.clear();
      }
      final missing = estimateEnvironment(data, [], noon);
      expect(missing.points, isNull);
      expect(missing.support, 0);
      final choices = RouteChoices([
        candidate(seconds: 40),
        candidate(seconds: 75),
        candidate(seconds: 100),
      ]);
      expect(rankedRoutes(choices, [missing, walk, drive]), [2, 1, 0]);
      expect(rankedRoutes(choices, [walk, walk, walk]), [0, 1, 2]);
      expect(choices.selected, choices.fastest);
    },
  );
}
