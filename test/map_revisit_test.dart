import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/map_preview.dart';
import 'package:guardme/services/map_client.dart';
import 'package:latlong2/latlong.dart';

class _MemoryTiles extends TileProvider {
  final image = MemoryImage(TileProvider.transparentImage);

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      image;
}

void main() {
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
