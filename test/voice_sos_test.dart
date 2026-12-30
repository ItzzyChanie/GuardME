import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardme/features/sos/sos_sheet.dart';
import 'package:guardme/features/voice_test.dart';
import 'package:guardme/main.dart';
import 'package:guardme/services/safety_services.dart';

void main() {
  for (final action in ['cancel', 'disable', 'stale', 'interrupt']) {
    testWidgets('voice candidate and shared SOS sheet $action', (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      const channel = MethodChannel('guardme/voiceTest');
      final messenger = t.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'claimVoice') {
          return call.arguments == 7 && action != 'stale';
        }
        if (call.method == 'voiceVisible') {
          expect(call.arguments, {'id': 7, 'seconds': 3, 'test': true});
          return true;
        }
        if (call.method == 'voiceOutcome') {
          calls.add(call.arguments['state'] as String);
          return null;
        }
        return 'listening';
      });
      await t.pumpWidget(const MainApp());
      await t.pumpAndSettle();
      await voiceTest.policy(true);
      void send() {
        messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('voiceCandidate', 7),
          ),
          (_) {},
        );
      }

      send();
      send();
      await t.pumpAndSettle();
      expect(calls.where((c) => c == 'claimVoice'), hasLength(1));
      if (action == 'stale') {
        expect(find.byType(SosSheet), findsNothing);
      } else {
        expect(
          t.widget<SosSheet>(find.byType(SosSheet)).trigger,
          SosTrigger.voice,
        );
        expect(find.text('Triggered by Voice Detection'), findsOneWidget);
        expect(find.text('Cancel SOS'), findsOneWidget);
        if (action == 'cancel') {
          await t.tap(find.text('Cancel SOS'));
        } else {
          if (action == 'disable') {
            await voiceTest.policy(false);
          } else {
            t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          }
          await t.pump();
          expect(calls, contains('cancelled'));
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pump();
          expect(find.text('Cancel SOS'), findsNothing);
          await t.binding.handlePopRoute();
        }
        await t.pumpAndSettle();
        expect(calls, contains('sheetClosed'));
      }
      await t.pumpWidget(const SizedBox());
    });
  }
}
