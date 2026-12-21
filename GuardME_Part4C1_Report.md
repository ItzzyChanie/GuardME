# GuardME Part 4C.1 — Quick Settings SOS

21 December 2026 · Vivo V2061 · Android 12, API 31

**Final result for v0.4.0** — Accept Part 4C.1B on the tested Vivo, with a first-unlock limitation and larger-group live delivery deferred. See the [F1–F8 matrix](#final-decision-for-v040). The earlier sections below record build history, including failures that were subsequently fixed.

## Scope and implementation

The existing working tree contained the uncommitted Part 4 implementation. The owner restored the 4A and 4B reports and engineering handoff during implementation. The earlier B4 failure remains open. Both Vivo process termination and delayed sensor delivery were observed in the earlier trials. This shortcut requires a deliberate user action. It provides no unattended protection.

- Android files under `android/app/src/main` include the modified manifest, new `res/drawable/sos_shield.xml`, new Kotlin `SosTile.kt`, and modified `MainActivity.kt` and `EmergencySms.kt` under `kotlin/com/example/guardme`.
- Flutter changes cover `lib/main.dart`, `lib/features/more.dart`, `lib/features/sos/sos_sheet.dart` and `lib/services/{safety_services,sos_coordinator,emergency_sms}.dart`. Regression coverage is in `test/sos_test.dart`.
- System UI binds the permission-protected TileService. A tap starts a private, separate task using startActivityAndCollapse with an immutable PendingIntent on API 34+ and an explicit Intent below 34. One pending tap and one active confirmation are allowed per process. Task restoration cannot redeem an old tap.
- The tile starts its own Flutter engine on demand. Its entry point mounts only the restricted SosSheet with the existing coordinator. There are no navigation links, details, message previews or permission prompts. The same restricted presentation is used when unlocked. The separate engine costs startup time and memory while visible. No new persistent service, monitoring, wake lock, internet requirement or battery exemption.
- The default-off preference is a private Android boolean available before Flutter starts. Contacts, authorization and saved fixes remain in existing encrypted storage. The owner must acknowledge that anyone with the phone can trigger the shortcut. Android 8.1+ uses setShowWhenLocked. Older supported versions use FLAG_SHOW_WHEN_LOCKED. The window uses FLAG_SECURE and is excluded from Recents. The activity never dismisses keyguard. Android controls whether it can start above the lock screen.
- The existing coordinator creates the event ID and handles location, cached or unavailable fixes, settings checks and production formatting. Native submission requires release mode, a current focused interactive confirmation, three seconds elapsed and a matching event. Existing recipient checks, one-segment validation, duplicate protection, persistent 30-second cooldown and receipt handling remain in place. The tile shows aggregate status only. No automatic retries. Cancellation cannot recall an SMS already handed to Android.
- The first supervised APK required exactly two eligible recipients. The owner subsequently reported a one-contact failure after the countdown. That earlier build returned the same disabled state for a count mismatch and for missing authorization. The revised release supports any nonempty selection of eligible trusted contacts for all three triggers. The diagnostic debug profile keeps its separate protections.
- The original supervised shake trial turned motion off on completion, cancellation and a ten-minute timeout. Those automatic preference writes were removed. Explicit user controls and notification Stop remain available. The wake lock still has its ten-minute bound. This does not fix the Part 4B vendor or timing failures. Cancellation on loss of focus still applies to the current alert.
- Follow-up edits touch native Guardian.kt and ShakeAlert.kt, the Kotlin and Flutter integration files above, dashboard.dart, sms_setting.dart and location_settings.dart. The SMS switch reads the shared settings model. Writes are read back from encrypted storage and retention changes use current preferences. Additional regression tests are in test/emergency_sms_test.dart and test/safety_test.dart.

## Initial secure lock trial on Vivo before recovery changes

The owner enabled Allow SOS from Lock Screen, locked and woke the V2061, opened Quick Settings and tapped GuardME SOS. Vivo required a PIN before any countdown. Entering the PIN returned the owner to GuardME without a countdown. The owner reported no emergency message. The available trace has no confirmed locked countdown. It cannot establish which System UI component intercepted the tap. The earlier unlocked result cannot count as a locked success.

The initial configuration failed. The owner subsequently authorized a revised launch approach. See the recovery results below for the current status.

## Platform limits

[Android Quick Settings guidance](https://developer.android.com/develop/ui/views/quicksettings-tiles) describes system binding and locked-device behavior. Ordinary process death should allow fresh binding if the tile is installed and the package is available. Removing a task alone does not establish process death. The app has no Direct Boot path. Unlock once after reboot for credential-protected data. After explicit force-stop, reopen GuardME manually before relying on the tile. These are operational precautions pending device verification.

[Android's showWhenLocked API](https://developer.android.com/reference/android/app/Activity#setShowWhenLocked(boolean)) affects presentation after launch. It cannot force System UI to expose Quick Settings or permit a launch. If authentication is required, use the system prompt and retry manually only after checking the previous outcome. The unlocked tile and existing manual SOS remain supported paths. The phone's built-in emergency call screen is a separate option for emergency services. No accessibility or authentication workaround is used.

## Verification

- Flutter analysis passed with no issues. All 107 Flutter tests passed using one worker, including two new restricted-view tests. Those tests control the raster callback and native visibility result, check the delayed start and redaction, and verify cancellation or refusal without dispatch. They do not prove lock-screen presentation.
- The standalone Kotlin timing checks and 11 shake detector boundary checks passed. No emulator or injected device trigger was used.
- Supervised release APK built and installed in place with adb install -r using the project's existing local signing configuration. The release build uses the existing debug signing key and is intended for local acceptance. Later Dart formatting and lint braces do not change the installed behavior.
- Android reported exactly one matching service, com.example.guardme/.SosTile. After update the process was absent. After opening the app, the Guardian diagnostic showed motion and background false, listener unregistered and no Guardian service. Android SEND_SMS permission was granted. The owner separately confirmed the in-app automatic SMS switch was off.
- C1 passed. The owner manually added the tile. System UI reported the GuardME SOS tile label and accessibility description. The service was bound without Guardian running.

- C2 initially failed. Vivo closed Quick Settings and launched TileConfirmation, but the owner saw no countdown. The revised supervised APK waits for a rendered frame and 300 ms of continuous window focus before starting the three seconds. In-memory diagnostics capture lifecycle times and flags only. The revised build also updates the authorization explanation in `lib/features/sms_setting.dart`. Rebuilt, updated in place, analysis clean and 107/107 tests passed again.
- C2 passed on retest. The owner saw the countdown and cancelled. At elapsed time 357065804 ms the frame arrived before focus, which arrived 18 ms later. The presentation check passed at 357066124 ms and the screen closed at 357067166 ms. The motion and background switches were off, the listener unregistered and Guardian absent. C5 passed for activation without monitoring. C7 cancellation observed with automatic SMS disabled. The existing shake counter does not count tile submissions.

## Updated build and physical results

The updated APK was built with GUARDME_SUPERVISED=true and installed in place on 21 December 2026. Analysis passed and 110/110 Flutter tests passed with the same flag. The updated tests include an off/on authorization round trip with one selected contact, four eligible recipients plus an excluded contact, repeat dispatch rejection and cooldown expiry during a recipient loop. The production dispatcher checks Android's persisted event cooldown for all triggers. A blocked event remains blocked even when the timer expires during recipient processing. Prior handoffs cannot be recalled. Device, SIM and carrier limits can still cause partial delivery. There is no automatic retry.

| Test | Result | Evidence |
| --- | --- | --- |
| C1 Add tile | Passed | Owner added GuardME SOS and System UI displayed the tile. |
| C2 GuardME visible | Passed on retest | Owner cancelled the visible countdown after the focus fix. |
| C3 Other app | Passed | Owner observed and cancelled over Calculator on the updated release. |
| C4 Recents and cold start | Passed unlocked | After Recents removal a background process remained. Android am kill ended the background process. PID and services were absent and the package had stopped=false. The owner tapped the tile before reopening GuardME. New PID 10187 recorded presentation 901 ms after the tap callback and close 882 ms later. |
| C5 Monitoring disabled | Passed | Initial both-off observation above. During C4 motion was off, background preference on, no listener or Guardian service. |
| C6 Locked standby | Blocked | PIN required during the initial secure-lock test. No verified locked countdown. Unplugged standby and locked delivery withheld to avoid repeating the blocked path. |
| C7 Cancel | Passed with SMS off | Owner cancelled before three seconds. No live cancellation trial in this phase. |
| C8 Production delivery | Passed unlocked | A separate approved live tile alert reached both test phones. Owner checked each received exactly one additional message. |
| C9 Offline | Passed unlocked | Android showed Wi-Fi off, mobile data off, airplane mode off and no default network when SEND_SMS was used. |
| C10 Rapid taps | Passed for presentation | Two callbacks 153 ms apart produced one accepted countdown. The owner cancelled and reported no private details or navigation links. SMS was off for this check. Live double-tap delivery was not attempted. |

### Live evidence

1. The owner used Home's manual SOS for the first physical transmission after turning automatic SMS back on. There were zero shake gestures and two native handoffs at elapsed 375456180 and 375456252 ms with no network. The owner reported delivery confirmation for both contacts. This checks manual delivery after reauthorization with two contacts.
2. Following fresh approval, the owner tapped the Android Quick Settings tile once over another application. The unlocked tap arrived at 375566577 ms. Native presentation was accepted at 375567267 ms. The owner observed the three seconds, Checking Delivery and automatic closure. The close callback arrived at 375583172 ms. Android recorded a fresh SEND_SMS operation offline. The owner separately confirmed exactly one additional SMS on each of the two approved test phones. No retries. Tile sends are excluded from the earlier shake and manual handoff counter.

After testing, Wi-Fi was back on, the shake policy was unarmed and the motion preference was off. The background preference was on with no Guardian service, sensor listener or held Guardian wake lock. The last tile tap had lock-screen opt-in off. No power policy change.

### Original acceptance recommendation before lock-screen recovery

Accept the unlocked tile for this supervised Vivo configuration. Withhold secure-lock and unattended acceptance. The one-contact and larger-group paths have automated coverage only. Motion staying enabled after a real shake send still needs a distinct supervised physical trial. No live shake was requested for these two sends. Reboot, explicit force-stop and the API 34+ path remain untested. Existing Part 4B standby failures remain open. No commit or push.

Installed APK SHA-256 `351E4E1FC5C03541E595A8235BADDA8E4401DF698E49EBFE4FE33E4914C9543E`.

## Part 4C.1B — Lock-screen recovery

The updated tile has two private activity paths. With lock-screen opt-in enabled, a locked tap uses Android startActivity and a dedicated LockedTileConfirmation subclass declared with showWhenLocked. Both activities share the same restricted Flutter entry point, secure window, visibility checks, Cancel SOS button, coordinator, cooldown and dispatcher. A direct launch exception while locked requests authentication. A silent system refusal cannot be distinguished from a delayed launch and expires without a retry.

With opt-in off, a locked tap uses Android unlockAndRun. A successful callback has a separate launch window. The app never requests, sees or saves the PIN. TileRequest.kt binds the route to a single tap, with explicit expiry and revocation checks. test/native/TileRequestCheck.kt covers one-time consumption, duplicate taps, permission revocation, authentication, late callbacks and relocking. Updated files also include AndroidManifest.xml, SosTile.kt, more.dart and sos_sheet.dart.

On the first recovery build the owner confirmed a visible countdown over the secure lock screen. Android recorded DIRECT at elapsed 376657568 ms, creation with locked=true and accepted presentation at 376658179 ms. Keyguard remained secure and input restricted after closure. The owner reported cancelling, but closure came 6035 ms after presentation, too late to verify cancellation within three seconds. Automatic Emergency SMS was off.

The first unlock-first trial produced a successful authentication callback at 376565565 ms followed by activity creation 101 ms later with locked=true. The app declined the launch. The correction waits for keyguard dismissal after a successful callback, checks the lock state again, and abandons the request on screen-off or expiry. There is no countdown during authentication.

### Final recovery build

APK SHA-256 `F3D2054F918BEEA04FBDBD2E44852FB0E9093E64FF0469D935F6E202CBA97EC2`. Updated in place. Flutter analysis passed, all 110 supervised Flutter tests passed, and the standalone Kotlin tile request checks passed. Automatic Emergency SMS and motion monitoring were off during the following checks.

| Physical check | Result |
| --- | --- |
| Allow SOS from Lock Screen off | Owner entered the system PIN. The authentication callback came at 377018402 ms. GuardME waited another 178 ms for keyguard dismissal. The activity opened unlocked and the owner cancelled 1591 ms into the countdown. |
| Allow SOS from Lock Screen on | The activity opened with locked=true. The countdown began 695 ms after the tap callback. The owner cancelled after 771 ms and confirmed no PIN prompt or private details. Android reported secure=true, showing=true, inputRestricted=true and occluded=false afterward. |
| Cancellation | Android's last SEND_SMS operation still predated both trials. The app did not initiate another transmission. |

The full three seconds start after the first rendered frame and stable focus. With opt-in enabled anyone holding the phone could activate SOS. Turning the switch off requires system authentication for locked taps. Use a fresh tap if a challenge expires. An authentication callback is valid for up to 30 seconds from the request. After the callback the keyguard must clear within four seconds. No credentials are collected.

### Unplugged check

Battery history showed 319.700 seconds screen-off on battery with the same GuardME PID 22350. The tile received a locked tap and selected UNLOCK, which requires the lock-screen opt-in to read false. The first request expired without a countdown. A later tap received an authentication callback, waited for keyguard dismissal, then showed the countdown. The owner confirmed PIN entry and cancellation. The trace shows cancellation after 1451 ms. The successful authenticated attempt followed reconnection. This run verifies receipt of a tap after standby and cannot establish PIN-free presentation on battery.

The owner confirmed the setting had been off and enabled it. Android UI inspection verified Allow SOS from Lock Screen checked before the direct-path standby trial. Battery history showed 283.707 seconds screen-off on battery, short of a full five minutes. Android recorded a DIRECT tap at 377919967 ms, locked activity creation, accepted presentation 623 ms after the tap and cancellation 1111 ms into the countdown. The owner confirmed no PIN and a locked return. After reconnection the device was already unlocked at the diagnostic snapshot. No new SMS operation was recorded. C6 now has physical evidence of PIN-free activation and cancellation after unplugged standby with motion off. This result does not establish long-duration standby or shake reliability.

### Approved locked transmission and acceptance

With explicit approval for one event to the same two test phones, the owner used the locked tile with motion off and USB connected. The Vivo recorded one DIRECT tap at 378023057 ms, valid locked activity creation at 378023104 ms, presentation at 378023728 ms and closure at 378037426 ms. Android recorded a new SEND_SMS operation and showed secure=true, showing=true, inputRestricted=true and occluded=false after closure. The owner confirmed exactly one additional SMS on each phone and return to the lock screen. No retry was performed.

**Accept the direct and post-PIN activation paths on the tested Vivo V2061 running Android 12.** Live delivery was verified on the direct locked path. The authenticated fallback and unplugged direct trial exercised cancellation. Other devices, explicit force-stop, reboot and longer unplugged intervals remain unverified. The Part 4B shake standby failures remain open. No battery or device-security settings were changed.

## Finalization — v0.4.0

The installed acceptance build is 0.4.0+2, Android release, GUARDME_SUPERVISED=true, built and installed over existing data on the Vivo V2061 running Android 12 (API 31). SHA-256 `0A5441635775E074EB2B2FC7A6B5C04F18DDA5EB2ED1AF1A52F37ED2C757EED0`. It uses the existing local development signing configuration. No signing material belongs in the repository.

### Safety review and regression checks

Review identified a manual countdown that could start during sheet entry and keep running through temporary loss of window focus. The separate tile engine also lacked a shared check for an active manual alert. The owner approved a fix before testing resumed. The release now reserves the manual workflow before presentation, waits for sheet entry and native focus, and invalidates the event on interruption. Native submission checks the same activity, event and elapsed time. The shared native gate checks active or pending SOS workflows and the persisted cooldown before activation. It never queues an automatic retry. Existing dispatcher checks remain in force for each recipient. A cancelled PIN prompt did not produce an authentication callback or countdown and the request expired.

Flutter analysis was clean. All 111 Flutter tests passed with the supervised flag and one worker. Standalone JVM verification passed the 11 detector cases, motion timing checks, tile request and authentication checks, and new SOS gate checks. The added tests exercise inactive and paused lifecycle transitions, interrupted and premature sends, owner mismatch, fresh and expired windows and event binding. The production opening remains exactly “GUARDME SOS! I might in danger right now. Need help. Contact me now.” Link-free coordinates, fallback and single-segment rules remain in place.

The earlier test reports describe previous builds. Finalization uses real physical activations separately from automated tests. No live trigger was injected.

### Physical evidence for non-transmission checks

- F4 and F8. After a manual countdown began, opening the shade cancelled it. Two tile taps were blocked and the owner saw no second countdown or SMS. A separate locked double-tap produced one countdown, blocked the second tap after 138 ms and cancelled after 1987 ms. The owner confirmed only the restricted screen was accessible. Home paused the protected activity and cancellation followed. Back and Home disclosed no contact, location, history, dashboard or Settings. With opt-in off, dismissing the PIN challenge produced no countdown. The request expired after 30 seconds. No new SMS operation was recorded. The earlier confirmed locked delivery and post-PIN trial remain the live and unlock references.
- F5. With the native preferences motion=false and background=false, no registered listener or Guardian service and automatic SMS disabled, the phone remained unplugged with display off for 953.769 seconds (15 min 53.769 s). No ADB polling or power-policy change during standby. The locked DIRECT tap opened a countdown after 707 ms. Cancellation followed 1771 ms later. The owner reported a locked return and Android recorded no new SEND_SMS operation. The later snapshot was already unlocked. This tests deliberate activation, not sensor survival.
- F7. Android am force-stop on the owner profile set stopped=true, removed the process and retained the panel entry. A physical tile tap before a manual launch started a new process, cleared stopped and showed one countdown. Native cancellation after 1786 ms produced no new SMS operation. This differs from the prior am kill trial where stopped stayed false.

F7 manual recovery also passed. The owner reopened GuardME, confirmed previous data and settings, and cancelled the manual countdown. F6 followed the approved force-stop check. Android boot count advanced from 151 to 152. The owner reported no usable panel or tile before the first unlock. The app does not declare Direct Boot support or copy protected data to device-protected storage. See [Android Direct Boot guidance](https://developer.android.com/privacy-and-security/direct-boot). After unlocking and relocking before reopening GuardME, the tile returned and requested authentication. The owner confirmed having turned off lock-screen access before reboot. Both requests expired without an authentication callback or transmission. Motion and background were still off and sensitivity remained High.

F6 continued. The owner confirmed contacts intact. After re-enabling the opt-in, relocking and tapping, Android recorded a valid locked launch, countdown and cancellation after 1584 ms. Keyguard remained secure with input restricted.

F1 and F2. Native monitoring in the foreground with USB power and background protection enabled started at boot elapsed 367.896 s. Medium was recorded earlier in the day. High was selected before force-stop and persisted across reboot. The owner used one eligible test phone and excluded the other. A physical shake cancelled 1201 ms into the countdown produced no handoff, and the owner reported no message. Active samples reached 8311 and then 10192. A separately approved foreground shake ran a 3000 ms countdown, made one native handoff and reached delivered. The owner verified exactly one SMS on the selected phone and zero on the excluded phone. No false disabled-SMS status. Samples rose from 13128 during cooldown to 14741 after it with both preferences true. A further physical shake was recognized and cancelled. Android SensorService showed the app UID sampling at 20000 microseconds with no batching requested. The first tile tap after the shake occurred 61.102 seconds after submission, outside the cooldown. It was cancelled.

F1 and F8 continued. With both approved recipients selected, the tile opened at 822510 ms and passed presentation at 823230 ms. Native handoffs followed at 826289 and 826346 ms. Each test phone received exactly one additional message according to the owner's inbox checks. The owner saw countdown feedback from the manual button during cooldown. Android recorded four blocks with 27, 23, 12 and 8 seconds remaining. No new handoff was recorded after expiry. The listener stayed active throughout. Samples rose from 25188 to 27827 across this cooldown. At 629.738 seconds into the same session, Android reported motion=true, background=true, service=true, registered=true and active=true with the wake lock expired. Samples rose from 33024 to 33203 by 633.213 seconds, averaging 52.44 Hz with zero recorded sample gaps or callback stalls over 250 ms. One callback exceeded the 150 ms freshness budget. This was a connected monitoring session, not a repeat of the failed Part 4B standby shake tests.

### Final decision for v0.4.0

| Profile | Classification | Basis |
| --- | --- | --- |
| F1 Persistent monitoring | Passed | Native preferences and rising sample counts after cancellation, both live routes, cooldowns and ten minutes. |
| F2 Single recipient | Passed | One confirmed production delivery and zero to the excluded phone. |
| F3 Larger groups | Deferred | Only two consenting test phones were available. Four eligible contacts plus an excluded contact passed automated dispatcher coverage. |
| F4 Lock-screen privacy | Passed | Restricted presentation, Back, Home, repeat tap, PIN cancellation and lock protection verified. Earlier supervised locked delivery verified exactly one message to each phone. No repeated locked transmission in finalization. |
| F5 Extended standby | Passed | PIN-free tile cancellation after 15 min 53.769 s on battery with both monitoring preferences off. |
| F6 Reboot | Passed with limitations | First unlock required. Saved settings, contacts, authenticated gating and relocked cancellation verified. |
| F7 Force-stop | Passed | On this Vivo the tile was still usable. Reopening manually and cancelling also worked. |
| F8 Cross-trigger guard | Passed | Manual held off the tile and an overlapping physical shake, repeated taps produced one screen and attempts in the cooldown were rejected without deferred submission. |

Accept Part 4C.1B on this Vivo V2061 configuration. No evidence of duplicate or unauthorized SMS in these trials. The two finalization transmissions yielded three confirmed receipts. Do not extrapolate to other devices or continuous locked shake protection. Future work includes physical delivery with three or more consenting recipients, other vendors and Android versions including API 34+, and continued investigation of Part 4B timing and process survival. Distribution signing and SMS permission eligibility need review before public release. Part 4C.2 remains outside this milestone.

### Installed state at handoff

GuardME 0.4.0 (2) remained installed. The owner restored both original test contacts to selected. Automatic Emergency SMS and Motion Detection were both confirmed off, Background Protection and Allow SOS from Lock Screen on, and sensitivity High by owner choice. Test Mode remained under the owner's control. Motion off left no registered accelerometer, Guardian foreground service or monitoring wake lock. No test contacts were added and no user data was cleared. No battery settings changed. The local reports archive, APK, device logs, local configuration and signing material are excluded from version control.
