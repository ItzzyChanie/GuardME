# GuardME Part 6B.1 — Official acceptance and restoration report

**Accepted on 26 December 2026.** The owner confirmed that all applicable physical checks for A, B and C, including controlled live SMS tests, passed on the Vivo V2061 running Android 12. This statement covers that device and the conditions exercised. No individual delivery outcomes, callback codes, timings or carrier measurements are inferred.

The recovery point is [part-6b1-accepted](https://github.com/ItzzyChanie/GuardME/tree/part-6b1-accepted) on GitHub main. It includes ten implementation commits and a documentation-only acceptance commit. The tag identifies the final commit. The source used for the APK remains `9df1a4d2a3ff120bc73425f1cb966d02264295c1`. The prior 12 recovery tags remain separate, bringing the recovery set to 13. Experimental sources remain in the original worktree and verified archive, outside this GitHub checkpoint.

## Baseline and preservation

The separate worktree `GuardME_6B1` uses branch `restore/part-6b1` from accepted main `7355e4b0d4ae400fa7a0a586296f26f8307eec94` following 9117434, 8f815db and 2304854. Twelve existing recovery tags were left alone. The original main at e0ba608 had 27 modified and 22 untracked files. The dated December 26 recovery audit guided selective restoration.

Archive `GuardME_recovery_backup_2026-12-26.tar.gz` verified against SHA-256 `3900A1911102AA6986761ABB669508F7430964EEE05D84C359EB35D120794150`. Final read-only comparison matched 208 tracked or non-ignored untracked files byte for byte, zero mismatches. The original still had zero staged, 27 modified and 22 untracked. Ignored private configuration was excluded. The recovered tree changed 20 code and test files before this report.

## Accepted inventory and evidence

The owner accepted the following restored features, including work outside the original roadmap. The counts describe completed automated gates, each with clean Flutter analysis, zero failures and no reported skips in its passing run. Counts overlap across gates. Native numbers count Kotlin JVM check programs.

| Group and commit | Files and restored behavior | Passing gate |
|---|---|---|
| A · 2d25132 | dashboard.dart and guardian.dart restore compact section spacing, 8 px Guardian padding and SOS margins, right badge and wrapped tiles. Adapted the original bouncing arrow below contacts for scroll-to-analytics, reduced motion, pause, visibility and disposal. Three available layout slots retain the unavailable capability indication. Existing navigation and safety sections remain. guardian_test.dart and safety_test.dart exercise the arrow, alignment, narrow layouts, themes and larger text. | 28 Flutter |
| B · a4042f9 | guardian.dart restores expandable Android and Vivo standby guidance and feedback. MainActivity.kt opens this package's Android settings and handles the notification response. Guardian.kt checks app and channel blocks separately from service state. A missing channel can be created on first use. dashboard.dart displays permission, SIM/service hints and the existing load reminder. Initial, manual and resume checks coalesce, expire after 3 seconds, reject stale responses and cancel timers on disposal. guardian_test.dart covers failure, denial and resume. Dispatcher unchanged in this group. | 30 Flutter, 7 native |
| C1 · 6bdeab4 | ShakeAlert.kt restores the tone at actual countdown start. Adapted for channel sound, ringer, volume, interruption filter, cancellation, timeout and overlapping tickets. CountdownCue.kt and CountdownCueCheck.kt cover 32 policy combinations. No background auto-send. | 8 native |
| C2 · 485d684 | EmergencySms.kt reads optional one-based default slot on API 29+ and SIM operator when ready. emergency_sms.dart, dashboard.dart and sms_setting.dart show available details with explicit unknowns. guardian_test.dart checks display cases. No enumeration or single-SIM fallback. | 54 Flutter, 8 native |
| C3 · d3705e2 | sms_setting.dart restores one-contact Messages draft with explicit confirmation, cost disclosure, no location, repeated-tap guard, fresh permission and eligibility checks, and unknown submission/delivery wording. sms_setting_test.dart exercises six mocked paths. No SOS dispatcher, history, counter or automatic retry. | 16 Flutter |
| C4 · 2061192 | link_free_sms.dart and SmsDiagnostics.kt use the exact opening “GUARDME SOS! I need help. Call me now.” Tests in link_free_sms_test.dart and emergency_sms_test.dart cover all four triggers, cached age, accuracy, fallback and shared prepared bodies. The existing release sheet uses the prepared body when available. Debug messages retain their test header. | 82 Flutter, 8 native |
| C5 · d08b642 | link_free_sms.dart counts the approved GSM subset, charging two septets for extensions and rejecting unsupported Unicode. ReceiptPolicy.kt and EmergencySms.kt require 1–155 Android units, 7-bit encoding and one segment. ReceiptPolicyCheck.kt and both SMS test files cover boundaries, multi-part rejection, alternate encodings, coordinates and time. | 58 Flutter, 8 native |
| C6 · 3e2b30b | emergency_sms.dart and emergency_sms_test.dart adapt the detector-only two-second delay to one shake-only recheck after an explicit radio/service failure, with 250 ms pause and 500 ms response budget. No retry after submission. Stops on cancellation, respects cooldown and rejects SIM changes. A timeout retains the original failure. | 76 Flutter |
| C7 · 811111a | sos_coordinator.dart and emergency_sms_test.dart restore immutable per-contact results and optional completion notification. Distinguish submitted, delivered, pending, unknown, modem and delivery errors. A changed late receipt refreshes the snapshot without rewriting history. Disposal clears the snapshot. | 83 Flutter |
| C7 follow-up · 9df1a4d | sos_coordinator.dart retains the widget and tile restriction on loading history. Native receipts still persist separately. | Final suite below |

### Scope and limitations

- SMS readiness has no access to prepaid balance, promo validity or guaranteed delivery. A ready SIM does not prove network registration. Airplane mode, absent or locked SIM, missing default, permission failure and unavailable information remain distinct where reported. A missing optional signal value does not block an otherwise authorized submission.
- **Coverage may be unknown.** The optional registration lookup was omitted. No new permissions requested or included. The original approach uses Android runtime `android.permission.READ_PHONE_STATE` for service state on the Vivo alongside coarse location and for subscription enumeration. It grants broader telephony visibility than these display fields need. Denial or omission leaves coverage unknown. The indicator cannot establish delivery or available credit. See [Android telephony API](https://developer.android.com/reference/android/telephony/TelephonyManager#getServiceState()).
- **Preserved for a later milestone** for the original single-active-SIM substitution and carrier-attributed send wording. Neither is reliable proof of routing or delivery. The approved default SIM and callback logic remain authoritative.
- For the supported five-minute, 5000 m policy, an example with negative boundary coordinates, 300 s age, approximate label and full UTC offset fits in 148 basic GSM units using compact wording. Coordinates retain six decimals. No timestamp-dropping variants remain. No-fix messages retain time and unavailable text. Android checks the actual body with SmsMessage.calculateLength and SmsManager.divideMessage and verifies exact reassembly. JVM checks validate the decision rules. The owner accepted live testing without reporting a per-message segment trace.
- Encrypted history and Alerts Sent retain the accepted event-based counting rule. One successful Android submission callback is sufficient per retained real event. Simulation, cancellation, failed-only and unknown-only events do not count. No diagnostic logging of message bodies or phone numbers was added.

## Audit dispositions outside this baseline

All items below are **Preserved for a later milestone**. This includes reference-only files that do not need to ship.

| Audit area | Preserved material and decision |
|---|---|
| Shared automatic safety work | Scrollable automatic consent, inactive alerts, full-screen shortcut, automaticCountdownV1, detector triggers, source-aware tickets, automatic background countdown, lock-screen cancellation, background history and SMS context changes, boot reminders, vibration and related declarations stay outside this build. No detector-specific routing was introduced. |
| Voice | Original build.gradle.kts CMake integration, CMakeLists.txt, speech.cpp, Whisper.cpp model and both licenses, LocalSpeech, Enrollment and encrypted calibration, SpeechWindow, microphone capture, VAD, matching, GuardianVoice, diagnostics, MainActivity hooks, Guardian and More controls, enrollment UI and all native and Flutter experimental tests remain in the preserved sources. |
| Hard fall | HardFallDetector, native checks, gyroscope freshness, accelerometer integration, channel and Guardian changes, injury icon, settings and experimental widget tests stay isolated. |
| Future review | The experimental MainActivity.kt may have a missing closing parenthesis in the full-screen permission expression and duplicate responses in voice diagnostics. Neither experimental block was restored or repaired. |
| Reference only | Duplicate root logo, internet-alert-fallback.md, Part 5/6 handoff and Part 6A report, 61 archive extras including tools, metadata, generated files, reports and captures remain excluded. Existing bundled logo retained. No internet fallback added. |

## Verification record

The clean tested and compiled source was `9df1a4d2a3ff120bc73425f1cb966d02264295c1`. The report was prepared separately after packaging.

| Final operation | Observed result |
|---|---|
| flutter analyze | No issues found, 34.8 s. Dependency resolution reported 32 newer incompatible versions. No upgrade or lockfile diff. |
| flutter test --concurrency=1 -r expanded | 03:26 +269 All tests passed. 269 passed, 0 failed, 0 skipped, 0 interrupted. Includes contacts, Safe Arrivals, storage, emergency coordination, simulation and denial paths, history, location, maps, navigation and UI regression suites. |
| Kotlin 2.2.21 JVM checks | 8 passed, 0 failed, 0 skipped, 0 interrupted. CompassHeading, CountdownCue, MotionStats, ReceiptPolicy, ShakeDetector, SosGate, TileRequest and WidgetRequest. |
| flutter build apk --release --no-pub with private defines | assembleRelease succeeded in 678.3 s. One Gradle worker. Compiler warnings included deprecated Android API usage in geolocator_android. |
| Internal tool/check_release.py | 13 passes including signature, debugging disabled, launcher, archive, no packaged private config or keystore, brand, ARM64 and map checks for three ABIs. Public release remains blocked by the debug signing identity and example package. |
| Integrity | git diff --check passed against 7355e4b. No source manifest or dependency changes. The merged aapt permission output matched all 13 lines against 6B. All 12 prior tags were present before tagging. |

**Internal APK** `GuardME_6B1\build\app\outputs\flutter-apk\app-release.apk`

- 56,151,257 bytes. SHA-256 independently confirmed as `0933eb3a73a2419d620e72570ede5861cdd89cc907dce67b5c67409ccd1c39b6`.
- Both packages are `com.example.guardme`, version 0.5.0, code 3. Both apksigner checks passed with certificate SHA-256 `70d353143319089858da79efb1d34b857516f173125b545233123f72102b9776`.
- Comparison APK SHA-256 `870f80375cbd5e6773d3fd7c37783bd5c199c631d33222bf7b649df5bf296616`. Compatible with the known Part 6B artifact by package, version and signer. Android installed the update in place. Despite an initial ADB error, the installed base APK SHA-256 matched the verified file exactly. UID, original install time and data directory were unchanged. Home showed Test Mode enabled after installation.
- Finalization reconfirmed source, APK size and digest, prior test log and preservation evidence. Only documentation changed after physical acceptance, so no rebuild, reinstall or additional live test was needed.

Earlier attempts were not acceptance runs. Arrow tests exposed foreground and lifecycle setup errors. Settings analysis found a braces lint, then five of 30 tests failed on pending timers. C3 had three braces lints. C4 had an obsolete cached-text expectation after compaction changed. A malformed regular expression caused eight analyzer diagnostics in the first C5 edit. These were corrected before the corresponding passing gates. Interrupted earlier sessions have no reliable aggregate result and are excluded from final counts.

## Owner-confirmed physical acceptance

| Group | Result and scope |
|---|---|
| 6B.1A | Passed compact Home, SOS spacing, arrow motion and scrolling, Guardian alignment and wrapping, enlarged text, dark mode and existing navigation. |
| 6B.1B | Passed expandable guidance, app settings shortcut, notification feedback, readiness states, manual and resume refresh and the regular load or active promo reminder. |
| 6B.1C | Passed guarded shake sound, cancellation and completion, available telephony details, test draft, shorter template, encoded length, service recheck, recipient results, late reconciliation, history and Alerts Sent. Manual, shake, widget and Quick Settings regression checks passed. |
| Controlled live SMS | Passed by owner confirmation. No further sends were initiated during finalization. |

**Send Test SMS** requires Test Mode off, authorization, SMS permission, explicit selection of one eligible trusted contact and confirmation of possible costs. GuardME opens Android Messages with this non-emergency draft and no location.

`[GuardME Test] No emergency. Please reply to confirm you received this SMS.`

The user sends manually. Opening the draft establishes neither submission nor delivery. It creates no emergency event and does not increase Alerts Sent.

**Emergency dispatch** retains the shared coordinator, guarded countdown and cancellation, trusted-contact and default-SIM checks, authorization, persisted cooldown, duplicate prevention and Test Mode separation. The link-free opening is exactly `GUARDME SOS! I need help. Call me now.` Fresh or eligible cached coordinates retain accuracy and time. An unavailable location still permits an SOS. No automatic SMS retry or internet fallback was added.

**Limitations** include Android service interruptions and Vivo standby restrictions, especially while locked and unplugged. Continuous monitoring is not guaranteed. Android 13+ notification prompts were not physically tested on Android 12. Public distribution remains deferred pending release signing, application identity, Android SMS permission policy review, privacy review, provider configuration and broader device and carrier compatibility checks.

## Roadmap

| Part | Feature | Status |
|---|---|---|
| 1–3 | Core emergency system | Completed |
| 4 | Guardian monitoring and shortcuts | Core completed |
| 5 | Intelligent map and navigation | Completed and backed up |
| 6A | Safe Arrivals | Accepted and backed up |
| 6B | SMS reliability | Accepted and backed up |
| 6B.1A | Home and visual restoration | Finalized and backed up |
| 6B.1B | Settings and usability | Finalized and backed up |
| 6B.1C | Additional emergency features | Finalized and backed up |
| 6C | Offline voice emergency detection | Next, implementation preserved |
| 6D | Hard-fall and impact detection | Preserved, pending |
| 6E | Guardian background reliability | Pending |
| 6F | Final integration and acceptance | Pending |
