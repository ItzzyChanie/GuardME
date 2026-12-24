import 'dart:async';
import '../services/map_diagnostics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../services/facilities.dart';
import '../services/map_client.dart';
import '../services/route_model.dart';
import '../ui.dart';

IconData placeIcon(Kind kind) => switch (kind) {
  Kind.police => Icons.local_police,
  Kind.fire => Icons.local_fire_department,
  Kind.hospital => Icons.local_hospital,
  Kind.clinic => Icons.medical_services,
  Kind.rescue => Icons.emergency,
  Kind.hall => Icons.account_balance,
  Kind.pharmacy => Icons.local_pharmacy,
  Kind.school => Icons.school,
  Kind.mall => Icons.local_mall,
  _ => Icons.storefront,
};

List<Facility> filtered(PlaceSample sample, Kind? kind) =>
    sample.items.where((f) => kind == null || f.kind == kind).toList();

Widget placeMarkers(
  PlaceSample sample,
  Kind? kind,
  ValueChanged<Facility> select,
) {
  final visible = <Facility>[];
  for (final f in filtered(sample, kind)) {
    if (visible.any((other) => meters(f.point, other.point) < 45)) continue;
    visible.add(f);
    if (visible.length == 8) break;
  }
  return MarkerLayer(
    markers: [
      for (final f in visible)
        Marker(
          point: f.point,
          width: 40,
          height: 40,
          child: Material(
            shape: const CircleBorder(),
            color: sample.group == PlaceGroup.assistance
                ? blue
                : const Color(0xff17645b),
            elevation: 3,
            child: IconButton(
              tooltip: f.label,
              onPressed: () => select(f),
              icon: Icon(placeIcon(f.kind), color: Colors.white, size: 21),
            ),
          ),
        ),
    ],
  );
}

Future<Facility?> placeInfo(
  BuildContext context,
  PlaceSample sample,
  Facility f, {
  bool offline = false,
}) => showModalBottomSheet<Facility>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            f.name ?? 'Name unavailable',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text('${sample.group.label} · ${f.kind.label}', style: labelStyle),
          Text(
            '${meters(sample.center, f.point).round()} m straight-line from search center',
          ),
          const Divider(),
          for (final field in [
            f.address ?? 'Address unavailable',
            f.phone ?? 'Phone unavailable',
            f.hours == null
                ? 'Hours unavailable'
                : 'Published hours · ${f.hours}',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: SelectableText(field),
            ),
          const Text(PlaceSample.source, style: bodyStyle),
          if (sample.stale(DateTime.now()))
            const Text('Older results · Refresh before relying on them.'),
          const Text(
            'Access, staffing and current operation are unverified. Check the entrance and local conditions.',
            style: bodyStyle,
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: blue),
            onPressed: offline ? null : () => Navigator.pop(context, f),
            icon: const Icon(Icons.directions),
            label: Text(
              offline ? 'Connect for directions' : 'Preview directions',
            ),
          ),
        ],
      ),
    ),
  ),
);

class Nearby extends StatefulWidget {
  const Nearby({
    super.key,
    required this.places,
    required this.center,
    required this.gps,
    required this.destination,
    required this.sample,
    required this.kind,
    required this.publish,
  });
  final Places places;
  final LatLng center;
  final Future<LatLng?> Function() gps;
  final LatLng? destination;
  final PlaceSample? sample;
  final Kind? kind;
  final void Function(PlaceSample?, Kind?) publish;
  @override
  State<Nearby> createState() => _NearbyState();
}

class _NearbyState extends State<Nearby> {
  late PlaceSample? sample = widget.sample;
  late PlaceSample? lastArea = widget.sample;
  late PlaceGroup group = sample?.group ?? PlaceGroup.assistance;
  late Kind? kind = widget.kind;
  bool busy = false;
  bool findingGps = false;
  Completer<void>? _cancel;
  void stopSearch() {
    searchId++;
    _cancel?.complete();
    _cancel = null;
    busy = findingGps = false;
  }

  @override
  void dispose() {
    stopSearch();
    super.dispose();
  }

  int searchId = 0;
  void switchGroup(PlaceGroup next) {
    if (next == group) return;
    final area = lastArea;
    final cached = area == null
        ? null
        : widget.places.cached(area.center, next, area.radius);
    setState(() {
      stopSearch();
      group = next;
      sample = cached;
      kind = null;
      error = null;
    });
    widget.publish(cached, null);
  }

  String? error;
  Future<void> search(
    LatLng? point, {
    int radius = 1000,
    bool refresh = false,
  }) async {
    if (busy) return;
    final began = mapDiagnostics ? MapDiagnostics.ms : 0;
    final cancel = _cancel = Completer<void>();
    final id = ++searchId;
    setState(() {
      busy = true;
      findingGps = point == null;
      error = null;
    });
    try {
      if (point == null) {
        point = await widget.gps();
        if (!mounted || id != searchId) return;
        if (mapDiagnostics) {
          MapDiagnostics.log('nearby gps ${MapDiagnostics.ms - began}');
        }
        setState(() => findingGps = false);
      }
      if (point == null) {
        throw const MapFailure('No recent GPS fix. Try map center.');
      }
      final result = await widget.places.find(
        point,
        group,
        radius: radius,
        refresh: refresh,
        cancel: cancel.future,
      );
      if (!mounted || id != searchId) return;
      lastArea = sample = result;
      kind = null;
      widget.publish(result, null);
      if (mapDiagnostics) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && id == searchId) {
            MapDiagnostics.log('nearby displayed ${MapDiagnostics.ms - began}');
          }
        });
      }
    } catch (e) {
      if (mounted && id == searchId) {
        error = e is MapFailure ? e.message : 'Nearby search unavailable.';
      }
    } finally {
      if (mounted && id == searchId) {
        _cancel = null;
        setState(() => busy = findingGps = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = sample;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          spacing: 8,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Nearby facilities', style: labelStyle),
                ),
                IconButton(
                  tooltip: 'View map',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.map_outlined),
                ),
              ],
            ),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              children: [
                for (final g in PlaceGroup.values)
                  ChoiceChip(
                    label: Text(g.label),
                    selected: g == group,
                    onSelected: (_) => switchGroup(g),
                  ),
              ],
            ),
            ValueListenableBuilder<bool>(
              valueListenable: widget.places.client.offline,
              builder: (_, offline, _) => Text(
                offline
                    ? 'Offline · Only cached results from the last 15 minutes are available. Details may have changed.'
                    : 'Search within 1 km of a point shared with Geoapify. Results may be incomplete.',
                style: bodyStyle,
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  onPressed: busy ? null : () => search(null),
                  child: const Text('My GPS'),
                ),
                TextButton(
                  onPressed: busy ? null : () => search(widget.center),
                  child: const Text('Map center'),
                ),
                if (widget.destination != null)
                  TextButton(
                    onPressed: busy ? null : () => search(widget.destination),
                    child: const Text('Destination'),
                  ),
              ],
            ),
            if (busy) ...[
              const LinearProgressIndicator(),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      findingGps
                          ? (s == null
                                ? 'Finding GPS…'
                                : 'Finding GPS · Showing earlier results')
                          : s == null
                          ? 'Searching nearby…'
                          : 'Refreshing · Showing earlier results',
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel search',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(stopSearch),
                  ),
                ],
              ),
            ],
            if (error != null)
              Text('${error!}${s == null ? "" : " Showing earlier results."}'),
            if (s != null) ...[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${s.items.length} mapped · ${s.radius ~/ 1000} km',
                    style: labelStyle,
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () {
                            if (widget.places.client.offline.value) {
                              setState(() => error = 'Connect to refresh.');
                              return;
                            }
                            search(s.center, radius: s.radius, refresh: true);
                          },
                    child: const Text('Refresh'),
                  ),
                  if (s.radius == 1000)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => search(s.center, radius: 3000),
                      child: const Text('Try 3 km'),
                    ),
                  TextButton(
                    onPressed: () {
                      widget.publish(null, null);
                      Navigator.pop(context);
                    },
                    child: const Text('Clear pins'),
                  ),
                ],
              ),
              if (s.stale(DateTime.now()))
                const Text('Results expired. Refresh to check again.'),
              if (s.items.isEmpty)
                Text(
                  s.incomplete
                      ? 'No usable facility details returned.'
                      : 'No mapped matches returned. Other facilities may exist.',
                )
              else ...[
                const Text(
                  'Straight-line from search center · Up to 8 spaced pins on map. Availability unverified.',
                  style: bodyStyle,
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 8,
                    children: [
                      for (final k in <Kind?>{
                        null,
                        ...s.items.map((f) => f.kind),
                      })
                        ChoiceChip(
                          label: Text(k?.label ?? 'All'),
                          selected: k == kind,
                          onSelected: (_) {
                            setState(() => kind = k);
                            widget.publish(s, k);
                          },
                        ),
                    ],
                  ),
                ),
                for (final f in filtered(s, kind))
                  ListTile(
                    leading: Icon(placeIcon(f.kind), color: blue),
                    title: Text(f.label),
                    subtitle: Text(
                      '${f.kind.label} · ${meters(s.center, f.point).round()} m',
                    ),
                    onTap: () async {
                      final chosen = await placeInfo(
                        context,
                        s,
                        f,
                        offline: widget.places.client.offline.value,
                      );
                      if (context.mounted && chosen != null) {
                        Navigator.pop(context, chosen);
                      }
                    },
                  ),
              ],
              const Text(PlaceSample.source, style: bodyStyle),
            ],
          ],
        ),
      ),
    );
  }
}
