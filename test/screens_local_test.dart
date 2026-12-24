import 'package:flutter/services.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/main.dart';
import 'package:guardme/services/safety_services.dart';

class Demo extends SafetyStorage {
  @override
  Future<SafetySettings> read() async => const SafetySettings();
}

void main() {
  testWidgets('screens', (t) async {
    await t.runAsync(() async {
      for (final f in ['Plus Jakarta Sans', 'MaterialIcons']) {
        final loader = FontLoader(f)
          ..addFont(
            rootBundle.load(
              f == 'MaterialIcons'
                  ? 'fonts/MaterialIcons-Regular.otf'
                  : 'assets/fonts/PlusJakartaSans.ttf',
            ),
          );
        await loader.load();
      }
    });
    t.view.physicalSize = const Size(360, 760);
    t.view.devicePixelRatio = 1;
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MainApp(storage: Demo()),
      ),
    );
    await t.pumpAndSettle();
    for (final tab in ['Home', 'Map', 'Contacts', 'Tips', 'More', 'Settings']) {
      await t.ensureVisible(find.text(tab).last);
      await t.pumpAndSettle();
      await t.tap(find.text(tab).last);
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await t.pumpAndSettle();
      await t.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        File(
          'build/${const String.fromEnvironment("LABEL")}$tab.png',
        ).writeAsBytesSync(
          (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!.buffer.asUint8List(),
        );
      });
    }
    await t.pumpWidget(const SizedBox());
  });
}
