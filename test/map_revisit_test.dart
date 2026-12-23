import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/map_preview.dart';
import 'package:guardme/services/map_client.dart';
import 'package:latlong2/latlong.dart';

class _TileCache implements MapCachingProvider {
  int reads = 0;
  @override
  bool get isSupported => true;
  @override
  Future<CachedMapTile?> getTile(String url) async {
    reads++;
    return (
      bytes: TileProvider.transparentImage,
      metadata: CachedMapTileMetadata(
        staleAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
        lastModified: null,
        etag: null,
      ),
    );
  }

  @override
  Future<void> putTile({
    required String url,
    required CachedMapTileMetadata metadata,
    Uint8List? bytes,
  }) async {
    fail('An offline cache hit should not write a tile');
  }
}

class _MemoryTiles extends TileProvider {
  final image = MemoryImage(TileProvider.transparentImage);

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      image;
}

void main() {
  testWidgets('network tile provider decodes a fresh cache hit offline', (
    tester,
  ) async {
    final client = MapClient('test')..offline.value = true;
    final cache = _TileCache();
    final provider = NetworkTileProvider(
      httpClient: client,
      cachingProvider: cache,
    );
    addTearDown(client.close);
    addTearDown(provider.dispose);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final context = tester.element(find.byType(ScaffoldMessenger));
    final image = provider.getImageWithCancelLoadingSupport(
      const TileCoordinates(1, 2, 3),
      TileLayer(urlTemplate: tileTemplate, tileProvider: provider),
      Completer<void>().future,
    );
    Object? failure;
    await tester.runAsync(
      () =>
          precacheImage(image, context, onError: (error, _) => failure = error),
    );
    expect(cache.reads, 1);
    expect(failure, isNull);
    await tester.pump();
  });

  testWidgets('a fully cached pan, zoom and return keeps every target tile', (
    tester,
  ) async {
    final provider = _MemoryTiles();
    final controller = MapController();
    addTearDown(controller.dispose);
    const a = LatLng(10.3157, 123.8854);
    const b = LatLng(10.3157, 123.8974);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final context = tester.element(find.byType(ScaffoldMessenger));
    await tester.runAsync(() => precacheImage(provider.image, context));
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 393,
            height: 639,
            child: FlutterMap(
              options: const MapOptions(initialCenter: a, initialZoom: 16),
              mapController: controller,
              children: [
                TileLayer(
                  tileProvider: provider,
                  tileDimension: tileDimension,
                  zoomOffset: -1,
                  panBuffer: 0,
                  keepBuffer: 1,
                  tileDisplay: mapTileDisplay,
                  tileUpdateTransformer: TileUpdateTransformers.throttle(
                    const Duration(milliseconds: 120),
                  ),
                  tileBuilder: (_, child, tile) => KeyedSubtree(
                    key: ValueKey(tile.coordinates),
                    child: child,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    for (final (center, zoom) in [(a, 16.0), (b, 16.0), (b, 17.0), (a, 16.0)]) {
      controller.move(center, zoom);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 150));
      final bounds = controller.camera.pixelBounds;
      for (
        var x = (bounds.left / 512).floor();
        x < (bounds.right / 512).ceil();
        x++
      ) {
        for (
          var y = (bounds.top / 512).floor();
          y < (bounds.bottom / 512).ceil();
          y++
        ) {
          final tile = find.byKey(
            ValueKey(TileCoordinates(x, y, zoom.round())),
          );
          final image = find.descendant(
            of: tile,
            matching: find.byType(RawImage),
          );
          expect(image, findsOneWidget);
          expect(tester.widget<RawImage>(image).image, isNotNull);
        }
      }
    }
  });
}
