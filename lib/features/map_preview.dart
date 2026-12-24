import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import '../services/navigation.dart';
import '../services/routing.dart';
import '../services/route_model.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/map_client.dart';
import '../services/map_diagnostics.dart';
import '../services/safety_location.dart';
import '../ui.dart';
import 'navigation_marker.dart';
import 'route_comparison.dart';
import 'environment_sheet.dart';
import 'nearby.dart';
import '../services/facilities.dart';
import '../services/environment.dart';
import '../services/osm_regions.dart';

// Keep fast typing responsive. If the user is entering one character at a
// time with longer gaps, avoid sending a prefix before every next keystroke.
Duration suggestionDelay(int editGapMs) =>
    Duration(milliseconds: editGapMs >= 160 && editGapMs <= 370 ? 380 : 160);

bool usableForNearby(Position? p, DateTime now) =>
    p != null &&
    validPosition(p, 50) &&
    usablePoint(locationOf(p)) &&
    !p.timestamp.isAfter(now) &&
    now.difference(p.timestamp) <= const Duration(seconds: 30);

// Defer pruning until after the camera update. Immediate pruning can use
// the preceding zoom's bounds when a cached image resolves synchronously.
const mapTileDisplay = TileDisplay.fadeIn(
  duration: Duration(milliseconds: 32),
  startOpacity: .95,
);

// A 512px tile covers the footprint of four 256px tiles at the next zoom.
bool isTileVisible(MapCamera camera, TileCoordinates tile) {
  if (tile.z != camera.zoom.round()) return false;
  final side =
      tileDimension * camera.getZoomScale(camera.zoom, tile.z.toDouble());
  final world = side * (1 << (tile.z - 1));
  final view = camera.pixelBounds;
  final x = (tile.x + .5) * side;
  final nearestX = x + ((view.center.dx - x) / world).round() * world;
  return view.overlaps(
    Rect.fromCenter(
      center: Offset(nearestX, (tile.y + .5) * side),
      width: side,
      height: side,
    ),
  );
}

class _MapGps extends LocationProvider {
  const _MapGps();
  Stream<Position> active(TravelMode mode) => Geolocator.getPositionStream(
    locationSettings: AndroidSettings(
      accuracy: LocationAccuracy.high,
      intervalDuration: Duration(
        milliseconds: mode == TravelMode.walking ? 1800 : 1000,
      ),
      // Keep stationary fixes for freshness, heading fallback and arrival confirmation.
      distanceFilter: 0,
    ),
  );
}

/// Owned by the home screen. No GPS stream or network client survives a tab change.
class MapSession {
  final pages = <PlaceSample>[];
  PlaceSample? pins;
  ({Destination destination, RouteChoices routes, LatLng? manual})? preview;
}

class MapPreview extends StatefulWidget {
  const MapPreview({
    super.key,
    this.client,
    this.session,
    this.routing,
    this.provider = const _MapGps(),
  });
  final MapClient? client;
  final MapSession? session;
  final RoutingProvider? routing;
  final LocationProvider provider;
  @override
  State<MapPreview> createState() => _MapPreviewState();
}

class _MapPreviewState extends State<MapPreview>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final map = MapController();
  final input = TextEditingController();
  final _searchVersion = ValueNotifier(0);
  final _editClock = Stopwatch();
  final focus = FocusNode();
  late final client = widget.client ?? MapClient(mapKey);
  late final places = Places(client);
  late final session = widget.session ?? MapSession();
  Timer? connectivity;
  int networkRevision = 0;
  bool get offline => client.offline.value;

  void restorePreview() {
    final saved = session.preview;
    if (saved == null || nav != null) return;
    dismiss();
    invalidate();
    movement++;
    setState(() {
      selected = saved.destination;
      input.text = saved.destination.label;
      choices = saved.routes;
      manual = saved.manual;
      mode = saved.routes.current.trip.mode;
      origin = saved.routes.current.trip.from;
    });
    frameRoutes();
    enrich(saved.routes);
  }

  final regions = OsmRegions();
  PlaceSample? pins;
  Kind? pinFilter;
  final environment = ValueNotifier<RouteEnvironment?>(null);
  final comparisons = ValueNotifier<ComparisonData>((
    rows: const [],
    pending: true,
  ));
  Timer? enrichment;
  int analysisId = 0;

  void chooseRoute(RouteChoices options, int index) {
    if (options != choices || nav != null || index == options.selected) return;
    setState(() => options.selected = index);
    environment.value = comparisons.value.rows.elementAtOrNull(index);
  }

  void enrich(RouteChoices options) {
    final id = ++analysisId;
    enrichment?.cancel();
    environment.value = null;
    final rows = List<RouteEnvironment?>.filled(options.routes.length, null);
    comparisons.value = (rows: List.of(rows), pending: true);
    bool obsolete() =>
        !mounted || paused || id != analysisId || choices != options;
    enrichment = Timer(const Duration(milliseconds: 800), () async {
      if (obsolete()) return;
      Future<void> load(int i) async {
        void publish(RouteEnvironment? data) {
          if (obsolete()) return;
          rows[i] = data;
          comparisons.value = (rows: List.of(rows), pending: true);
          environment.value = rows[options.selected];
        }

        try {
          // Reuse one midpoint search for all options, even after selection.
          publish(
            await analyzeRoute(
              options.routes[i],
              i == options.fastest && client.key.isNotEmpty ? places : null,
              obsolete,
              local: regions.enrich,
              onProgress: publish,
            ),
          );
        } catch (_) {
          publish(null);
        }
      }

      final primary = load(options.fastest);
      for (var i = 0; i < options.routes.length && !obsolete(); i++) {
        if (i != options.fastest) await load(i);
      }
      await primary;
      if (!obsolete()) {
        comparisons.value = (rows: List.unmodifiable(rows), pending: false);
      }
    });
  }

  void previewFacility(Facility? f) {
    if (!mounted || f == null || nav != null) return;
    if (offline) {
      notice(
        'Connect to plan a route. Cached places are available on the map.',
      );
      return;
    }
    resetRoute();
    pins = null;
    pinFilter = null;
    select((label: f.label, point: f.point));
  }

  Widget assistance(PlaceSample? sample) => AssistanceShortcut(
    sample: sample,
    browse: nearby,
    open: (page, facility) async {
      previewFacility(
        await placeInfo(context, page, facility, offline: offline),
      );
    },
  );

  // Share the map's existing lookup. A recent Android fix can satisfy a
  // kilometre-wide search while the map continues acquiring its live fix.
  Completer<Position?>? _nearbyPosition;

  Future<LatLng?> nearbyGps() async {
    if (paused || !mounted || nav != null) return null;
    final current = fix?.position;
    if (usableForNearby(current, DateTime.now())) return locationOf(current!);
    final live = locate(prompt: true);
    final early = _nearbyPosition;
    final p = early == null ? null : await early.future;
    if (!mounted || paused || nav != null) return null;
    if (usableForNearby(p, DateTime.now())) return locationOf(p!);
    await live;
    final updated = fix?.position;
    return mounted &&
            !paused &&
            nav == null &&
            usableForNearby(updated, DateTime.now())
        ? locationOf(updated!)
        : null;
  }

  Future<void> nearby() async {
    dismiss();
    final chosen = await showModalBottomSheet<Facility>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => Nearby(
        places: places,
        center: map.camera.center,
        destination: selected?.point,
        sample: pins,
        kind: pinFilter,
        gps: nearbyGps,
        publish: (sample, kind) {
          if (!mounted) return;
          setState(() {
            pins = sample;
            pinFilter = kind;
          });
          if (sample != null) {
            movement++;
            map.move(sample.center, sample.radius == 1000 ? 14 : 12.5);
          }
        },
      ),
    );
    previewFacility(chosen);
  }

  late final tiles = NetworkTileProvider(
    httpClient: client,
    cachingProvider: mapDiagnostics ? MeasuredTileCache() : null,
    attemptDecodeOfHttpErrorResponses: false,
  );
  SafetyLocation? lookup;
  LocationResult? fix;
  Destination? selected;
  List<Destination> suggestions = [];
  Timer? debounce, expiry;
  String? searchMessage, tileError;
  final failedTiles = Map<TileImage, String>.identity();
  int revision = 0, movement = 0, reload = 0;
  bool locating = false, searching = false;

  bool retrying = false;
  late final directions = Directions(
    client,
    onRetry: () {
      if (mounted && loading) setState(() => retrying = true);
    },
  );
  final bearing = BearingController();
  final sampleClock = Stopwatch();
  int gpsCount = 0, headingCount = 0, firstDirection = -1;
  void countDirection() {
    if (navigationMetrics && sampleClock.isRunning && bearing.value != null) {
      if (headingCount++ == 0) firstDirection = sampleClock.elapsedMilliseconds;
    }
  }

  final north = ValueNotifier(0.0);
  final marker = ValueNotifier(const LatLng(0, 0));
  late final AnimationController interpolation;
  LatLng? _from, _to;
  DateTime? lastCameraTurn;
  Timer? pendingTurn;
  bool headingUp = false;
  Future<void>? locatingNow;
  Widget? routeLayer;
  (RouteChoices, int, bool)? layerKey;

  void tickMarker() {
    final a = _from!, b = _to!, t = interpolation.value;
    moveMarker(
      LatLng(
        a.latitude + (b.latitude - a.latitude) * t,
        a.longitude + (b.longitude - a.longitude) * t,
      ),
    );
  }

  void moveMarker(LatLng point) {
    marker.value = point;
    if (following && nav != null && gpsError == null) centerOn(point);
  }

  void centerOn(LatLng point) {
    map.move(
      point,
      17,
      offset: Offset(0, -map.camera.nonRotatedSize.height * .10),
    );
  }

  void alignCamera({bool force = false}) {
    pendingTurn?.cancel();
    pendingTurn = null;
    if (!mounted || nav == null || paused) return;
    final angle = bearing.value;
    if (angle == null || !headingUp) {
      if (north.value != 0) {
        map.rotate(0);
        north.value = 0;
      }
      return;
    }
    if (!following) return;
    final now = DateTime.now();
    final delta = turnDelta(north.value, -angle);
    if (!force) {
      if (delta.abs() < 4) return;
      final previous = lastCameraTurn;
      if (previous != null) {
        final elapsed = now.difference(previous).inMilliseconds;
        if (elapsed >= 0 && elapsed < 240) {
          // A final sensor sample can fall inside the throttle window.
          // Read the latest bearing when the window ends, even if it settles.
          pendingTurn = Timer(
            Duration(milliseconds: 240 - elapsed),
            () => alignCamera(force: true),
          );
          return;
        }
      }
    }
    lastCameraTurn = now;
    map.rotate(-angle);
    north.value = -angle;
    centerOn(marker.value);
  }

  void orient() {
    if (headingUp) {
      headingUp = false;
    } else if (bearing.value == null) {
      notice('North up · Waiting for a reliable heading.');
      return;
    } else {
      headingUp = true;
      following = true;
    }
    alignCamera(force: true);
    setState(() {});
  }

  Widget compass() => ValueListenableBuilder<double>(
    valueListenable: north,
    builder: (_, angle, _) => IconButton(
      tooltip: headingUp ? 'Use north up' : 'Use heading up',
      onPressed: orient,
      style: IconButton.styleFrom(
        backgroundColor: Colors.white,
        elevation: 2,
        shadowColor: Colors.black26,
      ),
      icon: Transform.rotate(
        angle: angle * math.pi / 180,
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'N',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: blue,
              ),
            ),
            Icon(Icons.navigation, size: 18, color: red),
          ],
        ),
      ),
    ),
  );

  void loseFix(String reason) {
    interpolation.stop();
    nav?.signalLost();
    bearing.accept(null);
    if (gpsError != reason) setState(() => gpsError = reason);
  }

  void switchMode(TravelMode value) {
    if (offline || mode == value) return;
    invalidate();
    mode = value;
    calculate(switching: true);
  }

  late final requests = RouteRequests(widget.routing ?? directions);
  final hits = ValueNotifier<LayerHitResult<int>?>(null);
  TravelMode mode = TravelMode.walking;
  LatLng? manual, origin;
  RouteChoices? choices;
  Navigation? nav;
  StreamSubscription<Position>? tracking;
  Timer? monitor;
  String? routeError, gpsError;
  bool loading = false, following = false, paused = false;
  int generation = 0, trackId = 0;

  void invalidate() {
    analysisId++;
    enrichment?.cancel();
    generation++;
    retrying = false;
    requests.cancel();
    loading = false;
    routeError = null;
  }

  void stopTracking() {
    if (nav == null && !paused) return;
    pendingTurn?.cancel();
    pendingTurn = null;
    lastCameraTurn = null;
    if (navigationMetrics && sampleClock.isRunning) {
      sampleClock.stop();
      navMetric(
        'tracking ${mode.name} elapsed=${sampleClock.elapsedMilliseconds} fixes=$gpsCount changes=$headingCount firstMs=$firstDirection',
      );
    }
    trackId++;
    interpolation.stop();
    bearing.stop();
    if (north.value != 0) {
      if (!paused && mounted) map.rotate(0);
      north.value = 0;
    }
    headingUp = false;
    monitor?.cancel();
    tracking?.cancel();
    tracking = null;
    following = false;
    gpsError = null;
  }

  void resetRoute() {
    if (!paused) session.preview = null;
    invalidate();
    stopTracking();
    requests.clear();
    layerKey = null;
    routeLayer = null;
    choices = null;
    nav = null;
    origin = null;
    manual = null;
  }

  void frameRoutes() {
    final h = map.camera.nonRotatedSize.height;
    if (choices == null || h < 235) return;
    map.fitCamera(
      CameraFit.coordinates(
        coordinates: [
          origin!,
          selected!.point,
          for (final r in choices!.routes) ...r.points,
        ],
        padding: EdgeInsets.fromLTRB(
          56,
          88,
          82,
          math.min(previewHeight(h) + 16, h - 112),
        ),
        maxZoom: 18,
      ),
    );
  }

  Future<void> calculate({
    bool reroute = false,
    bool automatic = false,
    bool switching = false,
  }) async {
    if (offline || selected == null || loading || paused) return;
    final session = nav;
    if (reroute) {
      if (session == null ||
          gpsError != null ||
          !freshFix(fix?.position, DateTime.now(), mode)) {
        notice('Wait for a precise GPS fix.');
        return;
      }
      if (!session.reserve(DateTime.now(), manual: !automatic)) {
        if (!automatic) notice('Please wait for the recalculation cooldown.');
        return;
      }
    }
    invalidate();
    final timing = Stopwatch()..start();
    final id = generation;
    setState(() {
      loading = true;
      if (!reroute) {
        choices = null;
        origin = manual;
      }
    });
    try {
      LatLng? start = reroute ? null : manual;
      if (start == null) {
        if (!freshFix(fix?.position, DateTime.now(), mode)) {
          await locate();
          if (!mounted || generation != id) return;
        }
        final p = fix?.position;
        if (!freshFix(p, DateTime.now(), mode)) {
          throw RouteFailure(
            p == null
                ? fix?.detail ?? 'GPS unavailable.'
                : 'Need a recent, more precise GPS fix.',
          );
        }
        start = locationOf(p!);
      }
      final trip = (from: start, to: selected!.point, mode: mode);
      final pinned = manual != null;
      final gpsMs = timing.elapsedMilliseconds;
      final cached = reroute ? null : requests.recent(trip, pinned: pinned);
      if (switching && cached == null) {
        await Future<void>.delayed(const Duration(milliseconds: 220));
        if (!mounted || generation != id) return;
      }
      final result =
          cached ?? await requests.load(trip, pinned: pinned, refresh: reroute);
      if (!mounted || generation != id) return;
      choices = result;
      this.session.preview = (
        destination: selected!,
        routes: result,
        manual: manual,
      );
      enrich(result);
      origin = result.current.trip.from;
      if (reroute) {
        final replacement = Navigation(result.current)
          ..lastRequest = session!.lastRequest;
        final position = fix?.position;
        if (position != null && gpsError == null) {
          replacement.observe(position, DateTime.now());
        }
        nav = replacement;
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && generation == id) {
            frameRoutes();
            if (navigationMetrics) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && id == generation) {
                  navMetric(
                    'preview ${mode.name} cached=${cached != null} gps=$gpsMs frame=${timing.elapsedMilliseconds}',
                  );
                }
              });
            }
          }
        });
      }
    } catch (e) {
      if (!mounted || generation != id) return;
      routeError = e is RouteFailure ? e.message : 'Directions unavailable.';
      if (reroute) session!.failed = true;
    } finally {
      if (mounted && generation == id) {
        setState(() {
          loading = false;
          session?.pending = false;
        });
      }
    }
  }

  void follow() {
    following = true;
    final p = fix?.position;
    if (gpsError == null && freshFix(p, DateTime.now(), mode)) {
      centerOn(marker.value);
      alignCamera(force: true);
    } else if (p != null) {
      centerOn(locationOf(p));
    }
  }

  Future<void> startNavigation() async {
    if (loading || nav != null || paused) return;
    final id = generation;
    if (!freshFix(fix?.position, DateTime.now(), mode)) {
      await locate(prompt: true);
    }
    if (!mounted || generation != id || nav != null) return;
    final p = fix?.position;
    if (!freshFix(p, DateTime.now(), mode)) {
      notice(
        p == null
            ? fix?.detail ?? 'GPS unavailable.'
            : 'Wait for a more accurate GPS fix.',
      );
      return;
    }
    if (meters(locationOf(p!), choices!.current.points.first) >
        (mode == TravelMode.walking ? 40 : 65)) {
      notice('Move closer to the route start or route from GPS.');
      return;
    }
    expiry?.cancel();
    lookup?.cancel();
    manual = null;
    marker.value = locationOf(p);
    setState(() {
      nav = Navigation(choices!.current)..observe(p, DateTime.now());
      follow();
    });
    track();
  }

  Future<void> checkNetwork() async {
    if (paused || !mounted) return;
    final id = ++networkRevision;
    final bool? online;
    try {
      online = await const MethodChannel(
        'guardme/navigation',
      ).invokeMethod<bool>('online');
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
    if (!mounted ||
        paused ||
        id != networkRevision ||
        online == null ||
        offline != online) {
      return;
    }
    client.offline.value = !online;
    if (!online) {
      dismiss();
      if (loading) {
        invalidate();
        nav?.pending = false;
        if (choices == null && session.preview != null) {
          restorePreview();
        } else if (choices == null) {
          routeError = 'Connect to load directions.';
        }
      }
    } else {
      failedTiles.clear();
      tileError = null;
      reload++;
    }
    syncPreviewCompass();
    setState(() {});
  }

  void track() {
    if (navigationMetrics) {
      gpsCount = 0;
      headingCount = 0;
      firstDirection = -1;
      sampleClock
        ..reset()
        ..start();
    }
    final id = ++trackId;
    checkNetwork();
    final initial = fix?.position;
    if (initial != null) bearing.start(initial);
    monitor = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || id != trackId) return;
      final now = DateTime.now();
      bearing.expire(now);
      final p = fix?.position;
      if ((p == null || now.difference(p.timestamp).inSeconds >= 10) &&
          gpsError == null) {
        loseFix('GPS stale · Showing last fix');
      }
    });
    void failed() {
      if (!mounted || id != trackId) return;
      stopTracking();
      loseFix('GPS stopped. Check permission and location.');
    }

    try {
      final source = widget.provider;
      final stream = source is _MapGps
          ? source.active(mode)
          : source.positions();
      tracking = stream.listen(
        (p) {
          if (!mounted || id != trackId) return;
          final session = nav!;
          final now = DateTime.now();
          final last = fix?.position;
          if (last != null && !p.timestamp.isAfter(last.timestamp)) return;
          if (!freshFix(p, now, mode) ||
              now.difference(p.timestamp).inSeconds >= 10) {
            loseFix('Weak GPS · Showing last fix');
            return;
          }
          if (navigationMetrics) gpsCount++;
          if (last == null) bearing.start(p);
          final off = session.observe(p, now);
          final animate =
              gpsError == null &&
              interpolateFix(last, p, mode) &&
              !session.arrived;
          gpsError = null;
          fix = LocationResult.fix(p, false, now.difference(p.timestamp), null);
          bearing.accept(p);
          interpolation.stop();
          if (animate) {
            _from = marker.value;
            _to = locationOf(p);
            interpolation.forward(from: 0);
          } else {
            moveMarker(locationOf(p));
          }
          setState(() {
            if (session.arrived) {
              stopTracking();
              invalidate();
            }
          });
          if (off && !offline) calculate(reroute: true, automatic: true);
        },
        onError: (_) => failed(),
        onDone: failed,
        cancelOnError: true,
      );
    } catch (_) {
      failed();
    }
  }

  void endNavigation() {
    resetRoute();
    setState(() {
      nav = null;
      fix = null;
      choices = null;
      origin = null;
      selected = null;
      input.clear();
    });
    locate();
  }

  void pickOrigin(LatLng point) {
    if (offline || nav != null || selected == null) return;
    dismiss();
    invalidate();
    manual = point;
    calculate();
  }

  Widget lines() {
    final options = choices!;
    final current = options.selected;
    final key = (options, current, nav != null);
    if (key == layerKey && routeLayer != null) return routeLayer!;
    layerKey = key;
    return routeLayer = GestureDetector(
      onTap: () {
        final index = hits.value?.hitValues.firstOrNull;
        if (nav == null && index != null && choices == options) {
          chooseRoute(options, index);
        }
      },
      child: PolylineLayer<int>(
        hitNotifier: hits,
        polylines: [
          for (final i in [
            if (nav == null)
              for (var j = 0; j < options.routes.length; j++)
                if (j != current) j,
            current,
          ])
            Polyline<int>(
              points: options.routes[i].points,
              hitValue: i,
              strokeWidth: i == current ? 6 : 4,
              color: i == current ? blue : violet,
              borderStrokeWidth: 2,
              borderColor: Colors.white,
            ),
        ],
      ),
    );
  }

  IconData modeIcon(TravelMode value) => switch (value) {
    TravelMode.walking => Icons.directions_walk,
    TravelMode.driving => Icons.directions_car,
    TravelMode.motorcycle => Icons.two_wheeler,
  };

  Widget navigationBanner() {
    final n = nav!;
    final next = n.next;
    final text = n.arrived
        ? 'Reached the route endpoint'
        : gpsError ??
              (loading
                  ? 'Recalculating…'
                  : n.deviated
                  ? 'Off route · Directions may be outdated'
                  : n.failed
                  ? 'Update failed · Directions may be outdated'
                  : next == null
                  ? 'Follow the marked route'
                  : '${distanceLabel(next.distance)} · ${next.text}');
    return panel([
      Text(
        text,
        style: labelStyle,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      if (offline)
        const Text(
          'Offline · Following loaded route. Rerouting unavailable.',
          style: bodyStyle,
        )
      else if (tileError != null)
        const Text(
          'Updates may be unavailable · Using saved route in memory',
          style: bodyStyle,
        ),
    ], padding: 12);
  }

  List<Widget> routeControls() {
    final options = choices;
    final n = nav;
    if (n != null) {
      return [
        Row(
          children: [
            Icon(modeIcon(mode), color: blue),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                n.arrived
                    ? '${meters(n.route.points.last, selected!.point).round()} m from pin'
                    : '${distanceLabel(n.remaining)} · ~${timeLabel(n.eta)} left',
                style: labelStyle,
              ),
            ),
            if (!n.arrived)
              IconButton(
                tooltip: 'Recalculate',
                onPressed: loading || offline
                    ? null
                    : () => calculate(reroute: true),
                icon: const Icon(Icons.alt_route, color: blue),
              ),
          ],
        ),
        if (routeError != null) Text(routeError!, style: bodyStyle),
        if (!n.arrived && tracking == null)
          TextButton(onPressed: track, child: const Text('Retry GPS')),
        FilledButton(
          onPressed: endNavigation,
          style: FilledButton.styleFrom(backgroundColor: blue),
          child: const Text('End Navigation'),
        ),
      ];
    }
    return [
      Row(
        spacing: 8,
        children: [
          for (final m in TravelMode.values)
            Expanded(
              child: Material(
                color: mode == m ? blue : soft,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: offline ? null : () => switchMode(m),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 7,
                      horizontal: 3,
                    ),
                    child: Column(
                      spacing: 4,
                      children: [
                        Icon(
                          modeIcon(m),
                          size: 20,
                          color: m == mode ? Colors.white : blue,
                        ),
                        FittedBox(
                          child: Text(
                            m.label,
                            style: labelStyle.copyWith(
                              fontSize: 12,
                              color: m == mode ? Colors.white : ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 4),
      Row(
        spacing: 6,
        children: [
          Expanded(
            child: Text(
              manual == null
                  ? 'GPS start · Hold map to change'
                  : 'Pinned start',
              style: bodyStyle,
            ),
          ),
          if (manual != null)
            TextButton(
              onPressed: offline
                  ? null
                  : () {
                      invalidate();
                      manual = null;
                      calculate();
                    },
              child: const Text('Use GPS'),
            ),
          if (options != null)
            IconButton(
              tooltip: 'Fit routes',
              onPressed: frameRoutes,
              icon: const Icon(Icons.fit_screen, color: blue),
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
      if (loading) ...[
        Text(
          locating
              ? 'Checking GPS…'
              : retrying
              ? 'Retrying ${mode.label.toLowerCase()} directions…'
              : 'Finding ${mode.label.toLowerCase()} routes…',
          style: bodyStyle,
        ),
        const LinearProgressIndicator(semanticsLabel: 'Finding routes'),
      ],
      if (routeError != null)
        Row(
          children: [
            Expanded(child: Text(routeError!, style: bodyStyle)),
            TextButton(
              onPressed: offline ? null : () => calculate(),
              child: const Text('Retry'),
            ),
          ],
        ),
      if (options != null) ...[
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (i, r) in options.routes.indexed)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: ChoiceChip(
                    selected: i == options.selected,
                    selectedColor: blue.withValues(alpha: .12),
                    showCheckmark: false,
                    onSelected: (_) => chooseRoute(options, i),
                    label: Column(
                      spacing: 3,
                      children: [
                        Text(
                          '${timeLabel(r.seconds)} · ${distanceLabel(r.distance)}',
                          style: labelStyle,
                        ),
                        Text(
                          'Route ${i + 1}${i == options.fastest ? " · Fastest" : ""}',
                          style: bodyStyle.copyWith(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (meters(options.current.points.last, selected!.point) > 15) ...[
          Text(
            'Route ends ${distanceLabel(meters(options.current.points.last, selected!.point))} from pin.',
            style: bodyStyle,
          ),
          const SizedBox(height: 8),
        ],
        if (mode == TravelMode.motorcycle) ...[
          const Text(
            'Check signs and engine limits. Expressway avoidance is imperfect.',
            style: bodyStyle,
          ),
          const SizedBox(height: 8),
        ],
        FilledButton(
          onPressed: locating ? null : startNavigation,
          style: FilledButton.styleFrom(backgroundColor: blue),
          child: Text(locating ? 'Checking GPS…' : 'Start navigation'),
        ),
      ],
    ];
  }

  void updateTileWarning() {
    if (!mounted) return;
    String? message;
    for (final entry in failedTiles.entries) {
      if (isTileVisible(map.camera, entry.key.coordinates)) {
        message = entry.value;
        break;
      }
    }
    if (tileError != message) setState(() => tileError = message);
  }

  void tileFailed(TileImage tile, Object error, StackTrace? stack) {
    if (!mounted || failedTiles.containsKey(tile)) return;
    failedTiles[tile] = error is MapFailure
        ? error.message
        : 'Map incomplete. Check your connection.';
    scheduleMicrotask(updateTileWarning);
    tile.cancelLoading.future.then((_) {
      failedTiles.remove(tile);
      updateTileWarning();
    });
  }

  void syncPreviewCompass() {
    if (nav != null) return;
    final p = fix?.position;
    if (!paused && offline && p != null) {
      marker.value = locationOf(p);
      bearing.start(p);
    } else {
      bearing.stop();
    }
  }

  void watchNetwork() {
    checkNetwork();
    connectivity?.cancel();
    connectivity = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (timer.tick % 5 == 0) checkNetwork();
      if (offline && nav == null) bearing.expire(DateTime.now());
    });
  }

  @override
  void initState() {
    super.initState();
    // Create the ticker while TickerMode is available, even for a map that
    // closes before the first navigation fix.
    interpolation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    )..addListener(tickMarker);
    bearing.addListener(alignCamera);
    bearing.addListener(countDirection);
    places.cache.addAll(session.pages.where((s) => !s.stale(DateTime.now())));
    if (places.cache.contains(session.pins)) pins = session.pins;
    session.pages.clear();
    session.pins = null;
    watchNetwork();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) locate();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && paused) {
      paused = false;
      watchNetwork();
      if (nav != null) map.rotate(0);
      if (nav != null && !nav!.arrived) {
        following = true;
        track();
      } else if (nav == null) {
        if (choices != null) enrich(choices!);
        if (selected == null || offline) locate();
      }
    }
    if (state == AppLifecycleState.paused) {
      paused = true;
      connectivity?.cancel();
      if (nav == null) bearing.stop();
      invalidate();
      if (nav != null) {
        stopTracking();
        nav!.signalLost();
        nav!.pending = false;
        gpsError = 'Waiting for GPS…';
      } else if (selected != null && choices == null) {
        routeError = 'Route paused.';
      }
      client.cancelSearch();
      lookup?.cancel();
      debounce?.cancel();
      expiry?.cancel();
      revision++;
      setState(() {
        fix = null;
        searching = false;
        suggestions = [];
        searchMessage = null;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    connectivity?.cancel();
    session.pages
      ..clear()
      ..addAll(places.cache);
    session.pins = pins;
    lookup?.cancel();
    debounce?.cancel();
    expiry?.cancel();
    paused = true;
    bearing.removeListener(alignCamera);
    bearing.removeListener(countDirection);
    resetRoute();
    interpolation.dispose();
    bearing.dispose();
    north.dispose();
    marker.dispose();
    hits.dispose();
    directions.close();
    places.close();
    environment.dispose();
    comparisons.dispose();
    client.close();
    input.dispose();
    _searchVersion.dispose();
    focus.dispose();
    map.dispose();
    super.dispose();
  }

  Future<void> locate({bool prompt = false}) => locatingNow ??= _locate(
    prompt: prompt,
  ).whenComplete(() => locatingNow = null);

  Future<void> _locate({bool prompt = false}) async {
    if (locating || paused || nav != null) return;
    final early = _nearbyPosition = Completer<Position?>();
    final start = movement;
    setState(() => locating = true);
    try {
      if (prompt &&
          await widget.provider.permission() == LocationPermission.denied) {
        if (!mounted) return;
        final access = await Geolocator.requestPermission();
        if (access == LocationPermission.deniedForever) {
          if (mounted) {
            setState(
              () => fix = const LocationResult.missing(LocationIssue.blocked),
            );
          }
          return;
        }
      }
      if (!mounted) return;
      final request = SafetyLocation(
        onDevicePosition: (p) {
          if (!early.isCompleted && usableForNearby(p, DateTime.now())) {
            early.complete(p);
          }
        },
        provider: widget.provider,
        budget: const Duration(seconds: 12),
        maxAge: const Duration(seconds: 30),
      );
      lookup = request;
      final result = await request.get();
      if (!mounted || paused || nav != null) return;
      expiry?.cancel();
      setState(() => fix = result);
      syncPreviewCompass();
      final p = result.position;
      if (p != null) {
        if (start == movement && selected == null) {
          map.move(LatLng(p.latitude, p.longitude), p.accuracy > 500 ? 12 : 16);
        }
        expiry = Timer(const Duration(minutes: 2) - result.age, () {
          if (mounted) {
            setState(() => fix = null);
            syncPreviewCompass();
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => fix = const LocationResult.missing(LocationIssue.unavailable),
        );
      }
    } finally {
      if (!early.isCompleted) early.complete(null);
      _nearbyPosition = null;
      if (mounted) setState(() => locating = false);
    }
  }

  void dismiss() {
    client.cancelSearch();
    debounce?.cancel();
    revision++;
    focus.unfocus();
    searching = false;
    suggestions = [];
    searchMessage = null;
    _searchVersion.value++;
  }

  void changed(String raw, {bool immediate = false}) {
    if (offline && raw.isNotEmpty) return;
    final began = mapDiagnostics ? MapDiagnostics.ms : 0;
    final delay = suggestionDelay(_editClock.elapsedMilliseconds);
    _editClock
      ..reset()
      ..start();
    client.cancelSearch();
    debounce?.cancel();
    final id = ++revision;
    final query = raw.trim();
    final center = map.camera.center;
    final cached = client.suggestions.lookup(query, center);
    if (selected != null) {
      setState(() {
        resetRoute();
        selected = null;
      });
    }
    suggestions = cached.places;
    searching = query.length >= 3 && !cached.exact;
    searchMessage = searching && suggestions.isEmpty ? 'Searching…' : null;
    _searchVersion.value++;
    if (mapDiagnostics && cached.places.isNotEmpty) {
      MapDiagnostics.log(
        'suggest cache ${cached.exact ? "exact" : "partial"} ${MapDiagnostics.ms - began}',
      );
    }
    if (!searching) return;
    debounce = Timer(immediate ? Duration.zero : delay, () async {
      try {
        final results = await client.search(query, center);
        if (!mounted || revision != id) return;
        searching = false;
        suggestions = results;
        if (mapDiagnostics) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && revision == id) {
              MapDiagnostics.log(
                'suggest displayed ${MapDiagnostics.ms - began}',
              );
            }
          });
        }
        searchMessage = results.isEmpty
            ? 'No matches in the Philippines.'
            : null;
        _searchVersion.value++;
      } catch (error) {
        if (mounted && revision == id) {
          searching = false;
          searchMessage = error is MapFailure
              ? error.message
              : 'Search unavailable. Tap to retry.';
          _searchVersion.value++;
        }
      }
    });
  }

  void select(Destination place) {
    if (offline) return;
    dismiss();
    movement++;
    input.text = place.label;
    setState(() => selected = place);
    map.move(place.point, 16);
    calculate();
  }

  Widget searchBox(double height) => Material(
    color: Theme.of(context).colorScheme.surface,
    elevation: 3,
    shadowColor: Colors.black26,
    borderRadius: BorderRadius.circular(16),
    clipBehavior: Clip.antiAlias,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: input,
          focusNode: focus,
          enabled: client.key.isNotEmpty,
          readOnly: offline,
          onChanged: changed,
          textInputAction: TextInputAction.search,
          onSubmitted: (text) {
            if (selected == null &&
                (!searching || (debounce?.isActive ?? false))) {
              changed(text, immediate: true);
            }
          },
          onTap: () {
            if (selected != null) {
              input.selection = TextSelection(
                baseOffset: 0,
                extentOffset: input.text.length,
              );
            } else if (!searching && input.text.isNotEmpty) {
              changed(input.text, immediate: true);
            }
          },
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            filled: true,
            fillColor: Theme.of(context).colorScheme.surface,
            border: InputBorder.none,
            hintText: offline
                ? 'Offline · Search unavailable'
                : 'Search destination',
            hintStyle: bodyStyle,
            prefixIcon: const Icon(Icons.search, color: blue),
            suffixIcon: input.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear destination',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      input.clear();
                      changed('');
                      dismiss();
                    },
                  ),
          ),
        ),
        if (searchMessage != null || suggestions.isNotEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: height),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                if (searchMessage != null)
                  InkWell(
                    onTap: searching
                        ? null
                        : () => changed(input.text, immediate: true),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(searchMessage!, style: bodyStyle),
                    ),
                  ),
                for (final place in suggestions)
                  ListTile(
                    leading: const Icon(Icons.place_outlined, color: blue),
                    title: Text(
                      place.label,
                      style: labelStyle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => select(place),
                  ),
              ],
            ),
          ),
      ],
    ),
  );

  Widget control(String label, IconData icon, VoidCallback action) =>
      IconButton(
        tooltip: label,
        icon: Icon(icon, color: blue),
        onPressed: action,
        style: IconButton.styleFrom(
          backgroundColor: Colors.white,
          elevation: 2,
          shadowColor: Colors.black26,
        ),
      );

  void zoom(int delta) {
    movement++;
    following = false;
    map.move(map.camera.center, map.camera.zoom + delta);
  }

  Widget sheet({bool embedded = false}) {
    final p = fix?.position;
    final status = locating
        ? 'Finding your location…'
        : p != null
        ? 'Last fix ±${p.accuracy.ceil()} m · Tap recenter to refresh'
        : fix?.detail ?? 'Tap recenter for your location.';
    final children = <Widget>[
      if (client.key.isEmpty)
        const Text(
          'Map setup required · Geoapify key missing',
          style: labelStyle,
        ),
      if (offline && nav == null)
        const Text(
          'Offline · Cached map and places only. New routes require internet.',
          style: bodyStyle,
        ),
      if (choices == null && session.preview != null && !loading)
        TextButton(
          onPressed: restorePreview,
          child: const Text('Show last route'),
        ),
      if (!offline && tileError != null && nav == null)
        Row(
          children: [
            Expanded(child: Text(tileError!, style: bodyStyle)),
            TextButton(
              onPressed: () => setState(() {
                failedTiles.clear();
                tileError = null;
                reload++;
              }),
              child: const Text('Retry'),
            ),
          ],
        ),
      if (selected != null) ...routeControls(),
      if (selected == null || routeError != null && nav == null)
        Row(
          children: [
            const Icon(Icons.my_location, color: blue, size: 17),
            const SizedBox(width: 8),
            Expanded(child: Text(status, style: bodyStyle)),
            if (fix?.issue == LocationIssue.disabled ||
                fix?.issue == LocationIssue.blocked)
              TextButton(
                onPressed: () async {
                  try {
                    if (fix?.issue == LocationIssue.disabled) {
                      await Geolocator.openLocationSettings();
                    } else {
                      await Geolocator.openAppSettings();
                    }
                  } catch (_) {
                    if (mounted) notice('Open Android location settings.');
                  }
                },
                child: const Text('Settings'),
              ),
          ],
        ),
      if (selected == null) ...[
        const Divider(height: 22),
        const Text('Compare routes', style: labelStyle),
        const SizedBox(height: 4),
        const Text(
          'Choose a destination to see travel times and environmental estimates.',
          style: bodyStyle,
        ),
        const SizedBox(height: 10),
        assistance(pins),
      ],
    ];
    return embedded
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          )
        : panel(children, padding: 14);
  }

  double previewHeight(double height) => math.min(
    height * .66,
    height * .58 + (mode == TravelMode.motorcycle ? 58 : 20),
  );

  Widget routeSheet(RouteChoices options, double height) {
    return EnvironmentSheet(
      key: ObjectKey(options),
      initialHeight: previewHeight(height),
      builder: (toggle, expand) => ValueListenableBuilder<ComparisonData>(
        valueListenable: comparisons,
        builder: (_, data, _) {
          final samples = data.rows.elementAtOrNull(options.fastest)?.samples;
          final page = samples
              ?.where((s) => s.group == PlaceGroup.assistance)
              .firstOrNull;
          return RouteComparison(
            options: options,
            data: data,
            select: (i) => chooseRoute(options, i),
            toggleSheet: toggle,
            expandSheet: expand,
            controls: sheet(embedded: true),
            assistance: assistance(page),
          );
        },
      ),
    );
  }

  void notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Widget credits() => ColoredBox(
    color: Theme.of(context).colorScheme.surface,
    child: Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        children: [
          for (final item in [
            if (choices != null && mode != TravelMode.motorcycle)
              (
                '© openrouteservice.org by HeiGIT',
                'https://openrouteservice.org/',
              ),
            ('Powered by Geoapify', 'https://www.geoapify.com/'),
            ('© OpenMapTiles', 'https://openmaptiles.org/'),
            (
              '© OpenStreetMap contributors',
              'https://www.openstreetmap.org/copyright',
            ),
          ])
            InkWell(
              onTap: () async {
                try {
                  if (await launchUrl(
                    Uri.parse(item.$2),
                    mode: LaunchMode.externalApplication,
                  )) {
                    return;
                  }
                } catch (_) {}
                if (mounted) notice(item.$2);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                child: Text(
                  item.$1,
                  style: TextStyle(
                    fontSize: 11,
                    color: accent(context, blue),
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (mapDiagnostics) MapDiagnostics.log('build');
    final p = fix?.position;
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxHeight < 420;
              return Stack(
                children: [
                  FlutterMap(
                    mapController: map,
                    options: MapOptions(
                      initialCenter: const LatLng(12.88, 121.77),
                      initialZoom: 5,
                      minZoom: 3,
                      maxZoom: 19,
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                      onTap: (_, _) => dismiss(),
                      onLongPress: (_, point) => pickOrigin(point),
                      onMapEvent: (_) {
                        if (failedTiles.isNotEmpty) {
                          scheduleMicrotask(updateTileWarning);
                        }
                      },
                      onPositionChanged: (_, gesture) {
                        if (gesture) {
                          movement++;
                          following = false;
                        }
                      },
                    ),
                    children: [
                      if (client.key.isNotEmpty)
                        TileLayer(
                          key: ValueKey(reload),
                          urlTemplate: tileTemplate,
                          tileProvider: tiles,
                          tileDisplay: mapTileDisplay,
                          userAgentPackageName: 'com.example.guardme',
                          tileDimension: tileDimension,
                          zoomOffset: -1,
                          panBuffer: 0,
                          keepBuffer: 1,
                          evictErrorTileStrategy:
                              EvictErrorTileStrategy.notVisible,
                          tileUpdateTransformer:
                              TileUpdateTransformers.throttle(
                                const Duration(milliseconds: 120),
                              ),
                          maxNativeZoom: 19,
                          errorTileCallback: tileFailed,
                        ),
                      if (choices != null) lines(),
                      if (pins != null && nav == null)
                        placeMarkers(pins!, pinFilter, (f) async {
                          previewFacility(
                            await placeInfo(
                              context,
                              pins!,
                              f,
                              offline: offline,
                            ),
                          );
                        }),
                      MarkerLayer(
                        rotate: true,
                        markers: [
                          if (origin != null)
                            Marker(
                              point: origin!,
                              width: 36,
                              height: 36,
                              child: const CircleAvatar(
                                backgroundColor: Colors.white,
                                child: Icon(
                                  Icons.trip_origin,
                                  color: green,
                                  size: 34,
                                  semanticLabel: "Starting point",
                                ),
                              ),
                            ),
                          if (selected != null)
                            Marker(
                              point: selected!.point,
                              width: 42,
                              height: 42,
                              alignment: Alignment.topCenter,
                              child: Icon(
                                Icons.location_on,
                                color: violet,
                                size: 42,
                                semanticLabel: selected!.label,
                              ),
                            ),
                          if (p != null && nav == null && !offline)
                            Marker(
                              point: locationOf(p),
                              child: const CircleAvatar(
                                backgroundColor: Colors.white,
                                child: Icon(
                                  Icons.circle,
                                  color: blue,
                                  semanticLabel: 'Last location fix',
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (nav != null || offline && p != null)
                        NavigationMarker(
                          point: marker,
                          accuracy: p?.accuracy ?? 0,
                          bearing: bearing,
                          uncertain: gpsError != null,
                        ),
                    ],
                  ),
                  if ((choices == null || nav != null) &&
                      (!compact ||
                          selected != null &&
                              box.maxHeight > 180 &&
                              !focus.hasFocus))
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 12,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight:
                              box.maxHeight *
                              (selected == null
                                  ? .45
                                  : nav == null
                                  ? .53
                                  : .45),
                        ),
                        child: SingleChildScrollView(child: sheet()),
                      ),
                    ),
                  if (nav == null && !compact && !focus.hasFocus)
                    Positioned(
                      top: 76,
                      left: 16,
                      child: control(
                        'Nearby facilities',
                        Icons.local_hospital_outlined,
                        nearby,
                      ),
                    ),
                  if (box.maxHeight > 135)
                    Positioned(
                      top: nav == null ? 76 : 115,
                      right: 16,
                      child: Column(
                        children: [
                          if (!compact && nav == null)
                            control('Zoom in', Icons.add, () => zoom(1)),
                          if (!compact && nav == null)
                            control('Zoom out', Icons.remove, () => zoom(-1)),
                          if (nav != null) compass(),
                          control('Recenter', Icons.my_location, () {
                            dismiss();
                            if (nav != null) {
                              follow();
                            } else {
                              locate(prompt: true);
                            }
                          }),
                        ],
                      ),
                    ),
                  if (choices != null &&
                      nav == null &&
                      !focus.hasFocus &&
                      box.maxHeight > 180)
                    Positioned.fill(
                      left: 16,
                      right: 16,
                      top: 82,
                      bottom: 12,
                      child: routeSheet(choices!, box.maxHeight),
                    ),
                  Positioned(
                    // Keep the editable state when the keyboard hides the sheet.
                    key: const ValueKey('destination-search'),
                    top: 12,
                    left: 16,
                    right: 16,
                    child: nav != null
                        ? navigationBanner()
                        : ValueListenableBuilder<int>(
                            valueListenable: _searchVersion,
                            builder: (_, _, _) => searchBox(
                              (box.maxHeight - 74).clamp(0, 300).toDouble(),
                            ),
                          ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: client.loadingTiles,
                      builder: (_, loading, _) => loading
                          ? const LinearProgressIndicator(
                              minHeight: 3,
                              color: blue,
                              semanticsLabel: 'Loading map tiles',
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        credits(),
      ],
    );
  }
}
