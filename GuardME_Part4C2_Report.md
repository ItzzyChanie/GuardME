# GuardME Part 4C.2 | Home-screen SOS widget

## v0.5.0 finalization · Android 0.5.0 (3)

Accepted with documented limitations. The owner accepted the earlier Vivo trials, so no additional physical acceptance tests were performed during finalization. Flutter analysis was clean, all 122 Flutter tests passed and all six native check groups passed. See the [engineering handoff](GuardME_Part4_Handoff.md) for build verification and remaining limits. Persistent Notification SOS (Part 4C.3) remains deferred.

## Original acceptance evidence

**21–22 December 2026 · Vivo V2061, Android 12 (API 31) · Physical trials completed with limitations.** The physical trials used a locally signed candidate based on 75b343a, v0.4.0 (2). The later v0.5.0 milestone uses build 3.

## Setup and behavior

Touch and hold empty home-screen space, choose Widgets and place GuardME SOS. GuardME Settings → Safety Features → Home-screen SOS widget includes Add SOS Widget. The button requests pinning on compatible launchers and displays manual steps otherwise. Confirm placement in the launcher. Long-press to move, resize or remove. Removing an instance leaves contacts and monitoring preferences intact.

One resizable layout requests 2 × 1 cells on Android 12+ with a 110 × 40 dp minimum. Drag vertically to evaluate 2 × 2. The full rounded red panel is the button, with a white outline, existing shield and SOS label. Both sizes use the same action. Launcher grids, padding, pin support and resize handles vary. See [Android widget sizing and provider metadata](https://developer.android.com/develop/ui/views/appwidgets) and [pinning widgets](https://developer.android.com/develop/ui/views/appwidgets/discoverability).

## Implementation and safeguards

- A private AppWidgetProvider binds each RemoteViews button to an explicit immutable activity PendingIntent keyed by widget ID. The private single-task activity checks the action, current provider IDs, interactive unlocked device and restoration/history flags. It rechecks the binding before submission. Repeated taps on an existing activity do not create another countdown. No exported dispatch endpoint, permissions, periodic updates, network dependency, service or monitoring wake lock added.
- A cold launch reads encrypted settings in a dedicated Flutter entry point. It needs no previous in-memory tap, dashboard, Guardian service or sensor. Widget launches cannot use the tile's lock-screen exception. Quick Settings retains its existing authentication policy.
- The shared native guard checks other workflows and the persisted 30-second cooldown. Flutter waits for the first rasterized frame, resumed state and current route. The host checks visibility and focus before releasing the three-second countdown with Cancel SOS. Focus loss during countdown or leaving the activity terminates the attempt. Native submission requires a matching trigger and host, the same event and a valid visible time window.
- The existing coordinator and native dispatcher retain consent, Test Mode, permission and selected-recipient checks, fresh GPS, eligible encrypted cache or unavailable fallback, labeled coordinates, accuracy and time when available, one link-free GSM-7 segment and per-recipient results. The restricted screen shows aggregate status. No automatic retries or monitoring shutdown. The approved opening remains unchanged.

> GUARDME SOS! I might in danger right now. Need help. Contact me now.

## Changed files

| Area | Files |
| --- | --- |
| New Kotlin under android/app/src/main/kotlin/com/example/guardme | SosWidget.kt, WidgetRequest.kt |
| Modified Kotlin in the same directory | SosTile.kt, MainActivity.kt, EmergencySms.kt |
| Android under android/app/src/main | AndroidManifest.xml modified. Added res/xml/sos_widget.xml, res/layout/sos_widget.xml and res/drawable/sos_background.xml |
| Flutter under lib | main.dart, features/more.dart, features/sms_setting.dart, features/sos/sos_sheet.dart, services/safety_services.dart, services/sos_coordinator.dart, services/emergency_sms.dart |
| Regression tests | Added test/native/WidgetRequestCheck.kt and test/widget_settings_test.dart and extended test/sos_test.dart |
| Documentation | Added GuardME_Part4C2_Report.md and updated GuardME_Part4_Handoff.md and CHANGELOG.md |

## Verification

Standalone JVM checks passed for MotionStats, 11 ShakeDetector cases, TileRequest authentication and launch, SosGate and WidgetRequest. Flutter analysis reported no issues. All 118 Flutter tests passed with one worker, including the launcher prompt and manual fallback, rasterization and visibility checks, interruption, disabled authorization and missing recipients.

Release APK built successfully. Inspected the packaged manifest for both non-exported components and checked all three packaged Flutter architectures for widgetMain, Add SOS Widget and its manual fallback. SHA-256 of the installed candidate is `C70776A145A66D76A900417863D65FFBAE699CCFBF54B8D40A7402563A654B1A`.

## Physical acceptance

Six profiles passed and four passed with limitations (W1, W3, W5 and W7). No simulated triggers or Test Mode events were counted as device evidence. This is a locally signed acceptance APK using the existing debug key. Public distribution signing remains outside scope.

ADB identified the physical V2061 on API 31. Both the stock launcher and com.launcher.ios11.iphonex advertise pin confirmation activities. The latter is the default home app. Record launcher results separately. The owner confirmed Automatic Emergency SMS off before installation. These classifications require real launcher and phone evidence. Earlier tile and shake receipts are excluded.

| Profile | Classification | Evidence and remaining checks |
| --- | --- | --- |
| W1 Installation and appearance | Passed with limitations | Owner confirmed the in-app button opened a prompt and placed a widget approximately two icons wide by one high. Android bound ID 27 to the third-party launcher. Owner also reported a larger readable square consistent with 2 × 2. Exact square dimensions, stock launcher picker and alternate wallpaper contrast remain unverified. |
| W2 Activation | Passed | Owner saw the countdown and cancelled. PID 32305 recorded a valid unlocked launch, first frame before focus, focus at 2993306 ms, presentation at 2993608 ms and cancellation at 2995139 ms. Zero native handoffs. Motion off, background preference on, no running service, sensor or monitoring wake lock. |
| W3 Process termination | Passed with limitations | Swiping away recents ended PID 32305. Android already had an empty cached PID 8297. After am kill of that cached process, PID 8908 existed within two seconds, stopped=false. A real tap in PID 8908 opened confirmation without reopening the dashboard. Owner cancelled and reopened normally. No handoffs. The process was already resident and the startup component was not established. |
| W4 Independent operation | Passed | Same post-recents tap. Native presentation at 3206916 ms and cancellation at 3208469 ms. Owner and diagnostics confirmed both preferences off. Guardian service, registered sensor, active sampling and monitoring wake lock all false. |
| W5 Production SMS | Passed with limitations | Owner approved one offline event and confirmed one message in each of two inboxes, approved wording and location format. Two native handoffs and no further attempts observed. The owner saw Checking delivery. A final in-app delivery acknowledgement was not independently established. |
| W6 Offline production | Passed | Same authorized event as W5. No data connection. Both inboxes received one SMS with Last known location. This confirms cached fallback. The SMS label alone does not distinguish a system fix from GuardME’s encrypted cache. |
| W7 Overlap and cooldown | Passed with limitations | Owner double-tapped the larger widget and cancelled. Two separate presentations in the management interval were over 15 seconds apart, both cancelled without overlap or handoff. No further handoff through boot elapsed 529.61 s, over two minutes after the authorized pair. A subsequent disabled-SMS presentation at 496127 ms was outside cooldown. No physical tap was captured within the 30-second cooldown. The automated guard checks cover rejection and expiry. Opening Quick Settings cancelled the widget at 582964 ms. It was destroyed before the tile tap at 585935 ms. The tile countdown was cancelled at 589332 ms. Owner observed at most one countdown. No repeat transmission authorized. |
| W8 Management and persistence | Passed | Two sizes worked. IDs 27 and 28 both retained RemoteViews after same-version adb install -r. Both opened after replacement. Owner removed the square and the compact ID 27 remained functional. PID 15343 recorded cancellations at 1357 and 1384 ms without submission. Following the approved reboot and first unlock, ID 27 remained bound and opened before manual launch. PID 5624 recorded presentation at 56625 ms and cancellation at 58089 ms without submission. Both contact selections and disabled SMS consent persisted. Owner re-added a copy through the picker, moved it and verified activation. Cancellation followed after 1642 ms. Only compact ID 27 remained afterward. |
| W9 Force-stop | Passed | Owner approved force-stop. Android showed stopped=true, no PID and widget ID 27 still bound. Owner saw the widget and activated it before reopening GuardME. New PID 19848 recorded a valid presentation followed by cancellation at 1301 ms. After manual reopen, another tap cancelled at 1528 ms. Android reported stopped=false. No handoffs. This is specific to the tested configuration. |
| W10 Safeguards | Passed | W2 and W4 cancelled. Home interrupted presentation after 734 ms, followed by cancellation and destruction. A fresh countdown ended with owner-confirmed Automatic Emergency SMS is off feedback. No handoffs. With both contacts deselected the owner saw Select a trusted contact and restored both. With consent on and SEND_SMS verified denied, the owner saw permission blocked or revoked. PID 19018 recorded no native handoff. Owner switched consent off before Android permission restoration. |

One explicitly approved combined W5/W6 event ran with two selected consenting test contacts. Wi-Fi and mobile data were off, airplane mode was off and Android reported no default network before and after. One cellular subscription was in service. PID 23949 recorded the frame at elapsed 390178 ms, focus at 390217 ms, accepted presentation at 390517 ms and two native handoffs at 393639 and 393712 ms (3.122 and 3.195 s later). The owner saw Checking delivery. The screen closed at 411822 ms. Both receiving phones were checked by the owner and each had exactly one SMS. The owner confirmed the expected text, labeled coordinates, accuracy, timestamp and no link, and identified Last known as the location label. No names, numbers, message captures or coordinates were collected. The later Automatic Emergency SMS is off feedback is not a carrier receipt. The diagnostic label “tile” is shared by the two shortcut hosts. WidgetConfirmation identifies this event. Keep Automatic Emergency SMS off outside an approved trial. Test Mode remains owner-controlled. Do not infer force-stop or reboot behavior from the tile. The unresolved Part 4B locked, unplugged continuous shake limitation remains open.

## Historical state immediately after widget trials

ADB install -r succeeded on the V2061. Android reported GuardME 0.4.0 (versionCode 2, minSdk 24, targetSdk 36), the private SOS widget provider and zero bound instances immediately after the update. No app data was cleared. No contact records were added or removed. Test Mode remained owner-controlled. No changes to launcher defaults or battery settings. After trials, only compact widget ID 27 remained on com.launcher.ios11.iphonex. Both original test recipients were restored to selected by the owner. Automatic Emergency SMS confirmed off, Motion Detection off, Background Protection restored on, High sensitivity. Monitoring service, sensor and wake lock inactive. Android SMS permission granted with original flags after the user restored the choice in Settings. Wi-Fi restored on and reconnected, mobile data and airplane mode remained off.
