import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/map_client.dart';
import '../services/map_diagnostics.dart';
import '../services/safety_location.dart';
import '../ui.dart';

// Keep fast typing responsive. If the user is entering one character at a
// time with longer gaps, avoid sending a prefix before every next keystroke.
Duration suggestionDelay(int editGapMs) =>
    Duration(milliseconds: editGapMs >= 160 && editGapMs <= 370 ? 380 : 220);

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

class MapPreview extends StatefulWidget {
  const MapPreview({
    super.key,
    this.client,
    this.provider = const LocationProvider(),
  });
  final MapClient? client;
  final LocationProvider provider;
  @override
  State<MapPreview> createState() => _MapPreviewState();
}

class _MapPreviewState extends State<MapPreview> with WidgetsBindingObserver {
  final map = MapController();
  final input = TextEditingController();
  final _searchVersion = ValueNotifier(0);
  final _editClock = Stopwatch();
  final focus = FocusNode();
  late final client = widget.client ?? MapClient(mapKey);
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) locate();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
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
    lookup?.cancel();
    debounce?.cancel();
    expiry?.cancel();
    client.close();
    input.dispose();
    _searchVersion.dispose();
    focus.dispose();
    map.dispose();
    super.dispose();
  }

  Future<void> locate({bool prompt = false}) async {
    if (locating) return;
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
        provider: widget.provider,
        budget: const Duration(seconds: 12),
        maxAge: const Duration(seconds: 30),
      );
      lookup = request;
      final result = await request.get();
      if (!mounted) return;
      expiry?.cancel();
      setState(() => fix = result);
      final p = result.position;
      if (p != null) {
        if (start == movement) {
          map.move(LatLng(p.latitude, p.longitude), p.accuracy > 500 ? 12 : 16);
        }
        expiry = Timer(const Duration(minutes: 2) - result.age, () {
          if (mounted) setState(() => fix = null);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => fix = const LocationResult.missing(LocationIssue.unavailable),
        );
      }
    } finally {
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
    if (selected != null) setState(() => selected = null);
    suggestions = cached.places;
    searching = query.length >= 3 && !cached.exact;
    searchMessage = searching && suggestions.isEmpty ? 'Searching…' : null;
    _searchVersion.value++;
    if (!searching) return;
    debounce = Timer(immediate ? Duration.zero : delay, () async {
      try {
        final results = await client.search(query, center);
        if (!mounted || revision != id) return;
        searching = false;
        suggestions = results;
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
    dismiss();
    movement++;
    input.text = place.label;
    setState(() => selected = place);
    map.move(place.point, 16);
  }

  Widget searchBox(double height) => Material(
    color: Colors.white,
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
            fillColor: Colors.white,
            border: InputBorder.none,
            hintText: 'Search destination',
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
    map.move(map.camera.center, map.camera.zoom + delta);
  }

  Widget sheet() {
    final p = fix?.position;
    final status = locating
        ? 'Finding your location…'
        : p != null
        ? 'Last fix ±${p.accuracy.ceil()} m · Tap recenter to refresh'
        : fix?.detail ?? 'Tap recenter for your location.';
    return panel([
      if (client.key.isEmpty)
        const Text(
          'Map setup required · Geoapify key missing',
          style: labelStyle,
        ),
      if (tileError != null)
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
      const Divider(height: 16),
      const Text('Environmental score unavailable', style: labelStyle),
      const Text('No area assessment yet.', style: bodyStyle),
    ], padding: 14);
  }

  void notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Widget credits() => ColoredBox(
    color: Colors.white,
    child: Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        children: [
          for (final item in const [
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
                  style: const TextStyle(
                    fontSize: 10,
                    color: blue,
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
                      onMapEvent: (_) {
                        if (failedTiles.isNotEmpty) {
                          scheduleMicrotask(updateTileWarning);
                        }
                      },
                      onPositionChanged: (_, gesture) {
                        if (gesture) movement++;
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
                      MarkerLayer(
                        markers: [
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
                          if (p != null)
                            Marker(
                              point: LatLng(p.latitude, p.longitude),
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
                    ],
                  ),
                  if (!compact)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 12,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: box.maxHeight * .39,
                        ),
                        child: SingleChildScrollView(child: sheet()),
                      ),
                    ),
                  if (box.maxHeight > 135)
                    Positioned(
                      top: 76,
                      right: 16,
                      child: Column(
                        children: [
                          if (!compact)
                            control('Zoom in', Icons.add, () => zoom(1)),
                          if (!compact)
                            control('Zoom out', Icons.remove, () => zoom(-1)),
                          control('Recenter', Icons.my_location, () {
                            dismiss();
                            locate(prompt: true);
                          }),
                        ],
                      ),
                    ),
                  Positioned(
                    // Keep the editable state when the keyboard hides the sheet.
                    key: const ValueKey('destination-search'),
                    top: 12,
                    left: 16,
                    right: 16,
                    child: ValueListenableBuilder<int>(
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
