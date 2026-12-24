import 'dart:async';
import 'package:flutter/material.dart';
import '../services/environment.dart';
import '../services/environment_score.dart';
import '../services/route_comparison.dart';
import '../services/route_model.dart';
import '../ui.dart';

typedef ComparisonData = ({List<RouteEnvironment?> rows, bool pending});

// Keep a deeper ink for the golden band so small text remains legible.
typedef ScorePalette = ({Color ink, Color fill, Color tint});
ScorePalette scorePalette(int points) => switch (points) {
  <= 30 => (
    ink: red,
    fill: const Color(0xffd53136),
    tint: const Color(0xffffeeee),
  ),
  <= 50 => (
    ink: const Color(0xff805200),
    fill: const Color(0xffedb100),
    tint: const Color(0xfffff5d6),
  ),
  <= 80 => (ink: blue, fill: blue, tint: const Color(0xfff1f6ff)),
  _ => (
    ink: green,
    fill: const Color(0xff138449),
    tint: const Color(0xffe8f8ee),
  ),
};
String distanceLabel(double m) =>
    m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';
String timeLabel(double seconds) => '${(seconds / 60).ceil()} min';

String coverageLabel(AttributeCoverage coverage) {
  final percent = 100 * coverage.fraction;
  if (coverage.longestGap == 0) return '100%';
  if (percent == 0) return 'No data';
  final label = percent < 1
      ? '<1%'
      : percent > 99
      ? '>99%'
      : '${percent.round()}%';
  final gap = coverage.longestGap < 1
      ? '<1 m'
      : distanceLabel(coverage.longestGap);
  return '$label · Longest gap $gap';
}

class RouteComparison extends StatefulWidget {
  RouteComparison({
    required this.options,
    required this.data,
    required this.select,
    this.toggleSheet,
    this.expandSheet,
    this.controls,
    this.assistance,
  }) : super(key: ObjectKey(options));
  final RouteChoices options;
  final ComparisonData data;
  final ValueChanged<int> select;
  final VoidCallback? toggleSheet, expandSheet;
  final Widget? controls, assistance;

  @override
  State<RouteComparison> createState() => _RouteComparisonState();
}

class _RouteComparisonState extends State<RouteComparison> {
  bool open = false;
  late final Timer clock;
  final coverage = <RoadRoute, RoadCoverage>{};
  late List<EnvironmentScore?> scores;
  RouteChoices get options => widget.options;
  bool get pending => widget.data.pending;

  @override
  void initState() {
    super.initState();
    refresh();
    clock = Timer.periodic(
      const Duration(minutes: 1),
      (_) => setState(refresh),
    );
  }

  @override
  void didUpdateWidget(RouteComparison oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) refresh();
  }

  @override
  void dispose() {
    clock.cancel();
    super.dispose();
  }

  void refresh() {
    final now = DateTime.now().toUtc();
    final rows = widget.data.rows;
    final samples = rows.elementAtOrNull(options.fastest)?.samples ?? const [];
    scores = List.generate(options.routes.length, (i) {
      final data = rows.elementAtOrNull(i);
      if (data == null || data.route != options.routes[i]) return null;
      coverage.putIfAbsent(data.route, () => roadCoverage(data));
      return estimateEnvironment(data, samples, now);
    });
  }

  Widget meter(int value, String name, Color color) => LinearProgressIndicator(
    value: value / 100,
    minHeight: 8,
    borderRadius: BorderRadius.circular(8),
    color: color,
    backgroundColor: const Color(0xffdce3ee),
    semanticsLabel: '$name out of 100',
    semanticsValue: '$value',
  );

  Widget summary(EnvironmentScore? score) {
    final points = score?.points;
    final palette = points == null ? null : scorePalette(points);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: palette?.tint ?? soft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Environmental safety estimate',
                  style: labelStyle.copyWith(color: ink),
                ),
              ),
              if (points != null) ...[
                const SizedBox(width: 8),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    child: Text(
                      '$points/100',
                      style: titleStyle.copyWith(
                        fontSize: 17,
                        color: palette!.ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (points != null)
            Stack(
              children: [
                meter(points, 'Estimated environmental score', palette!.fill),
                if (pending)
                  const Positioned.fill(
                    child: LinearProgressIndicator(
                      color: Colors.white54,
                      backgroundColor: Colors.transparent,
                      borderRadius: BorderRadius.all(Radius.circular(8)),
                    ),
                  ),
              ],
            )
          else
            Text(
              pending
                  ? 'Checking route data…'
                  : 'Safety score unavailable · Too little road data.',
              style: bodyStyle,
            ),
        ],
      ),
    );
  }

  Widget row(int i, int rank, bool ranked) {
    final selected = options.selected == i;
    final route = options.routes[i];
    final info = coverage[route];
    final score = scores[i];
    final points = score?.points;
    final palette = points == null ? null : scorePalette(points);
    final local = widget.data.rows.elementAtOrNull(i)?.localStatus ?? '';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(
          color: selected ? blue : const Color(0xffd5dce7),
          width: selected ? 1.5 : 1,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Route ${i + 1}', style: labelStyle),
              if (ranked && points != null)
                badge(
                  'Rank $rank',
                  color: palette!.ink,
                  background: palette.tint,
                ),
              if (i == options.fastest)
                badge('Fastest', color: const Color(0xff08665f)),
              if (selected) badge('Selected'),
            ],
          ),
          Text(
            '${timeLabel(route.seconds)} · ${distanceLabel(route.distance)}',
            style: labelStyle,
          ),
          if (points != null) ...[
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$points/100',
                    style: labelStyle.copyWith(
                      color: palette!.ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  TextSpan(
                    text: ' · ${score!.support}% data support',
                    style: bodyStyle,
                  ),
                ],
              ),
            ),
            meter(points, 'Route ${i + 1} estimate', palette.fill),
          ] else
            Text(
              pending ? 'Checking data…' : 'Unranked · Insufficient data',
              style: bodyStyle,
            ),
          if (info != null) ...[
            Text('Surface · ${coverageLabel(info.surface)}', style: bodyStyle),
            Text('Road type · ${coverageLabel(info.type)}', style: bodyStyle),
          ],
          if (local.isNotEmpty) Text(local, style: bodyStyle),
          if (!selected)
            OutlinedButton(
              onPressed: () => widget.select(i),
              child: Text('Select route ${i + 1}'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final score = scores[options.selected];
    final single = scores.length == 1;
    final ranked =
        !pending && scores.where((s) => s?.points != null).length >= 2;
    final order = ranked
        ? rankedRoutes(options, scores)
        : List.generate(scores.length, (i) => i);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (widget.toggleSheet == null)
          summary(score)
        else
          InkWell(
            onTap: widget.toggleSheet,
            borderRadius: BorderRadius.circular(18),
            child: summary(score),
          ),
        ?widget.controls,
        if (score != null) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              badge(score.period, color: muted),
              badge('Data support ${score.support}%', color: muted),
            ],
          ),
          if (pending)
            const Text(
              'Preliminary · Checking nearby places and road details…',
              style: bodyStyle,
            ),
        ],
        const Text(
          'An estimate only. It cannot guarantee personal safety.',
          style: bodyStyle,
        ),
        ?widget.assistance,
        OutlinedButton.icon(
          icon: Icon(open ? Icons.expand_less : Icons.expand_more),
          label: Text(single ? 'Road data coverage' : 'Compare routes'),
          onPressed: () {
            setState(() => open = !open);
            if (open) widget.expandSheet?.call();
          },
        ),
        if (open) ...[
          if (ranked)
            const Text(
              'Highest estimate first. Ties favor shorter travel time.',
              style: bodyStyle,
            ),
          for (final (rank, i) in order.indexed) row(i, rank + 1, ranked),
          if (score != null && score.points != null) ...[
            const SizedBox(height: 2),
            const Text('What shaped this estimate', style: labelStyle),
            const Text(
              'Starting value 50. Changes are in points, rounded for display.',
              style: bodyStyle,
            ),
            for (final item in score.effects.entries)
              Row(
                spacing: 12,
                children: [
                  Expanded(child: Text(item.key, style: bodyStyle)),
                  Text(
                    '${item.value > 0 ? "+" : ""}${item.value.toStringAsFixed(1)}',
                    style: labelStyle,
                  ),
                ],
              ),
          ],
          const Text(
            'Data support measures how much weighted evidence was available. It does not predict accuracy. Unknown lighting and sidewalks add no points.',
            style: bodyStyle,
          ),
          const Text(
            'Nearby places are sampled around the fastest route’s midpoint. Access, staffing and opening hours are unverified.',
            style: bodyStyle,
          ),
        ],
      ],
    );
  }
}
