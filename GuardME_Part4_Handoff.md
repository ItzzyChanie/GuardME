# GuardME Part 4 | Engineering handoff

For the accepted interactive map, see the [Part 5B engineering handoff](GuardME_Part5B_Handoff.md).

## v0.5.0 · 22 December 2026 · Android 0.5.0 (3)

The owner accepted Parts 4C.2, 4D, 4E and the Safety Features UI with limitations on the basis of earlier Vivo V2061 Android 12 trials. No additional physical acceptance tests were performed during finalization. The GitHub backup uses main and the annotated [v0.5.0 tag](https://github.com/ItzzyChanie/GuardME/tree/v0.5.0), following v0.4.0 at `75b343abb7a3a287f6f3c77850d10e52e967d735`. Local signing remains unchanged. No public APK release.

- [Widget](GuardME_Part4C2_Report.md) covers launcher pinning, manual placement, resizing and guarded countdowns. Both consenting recipients confirmed one offline SMS each using Last known location.
- [Analytics](GuardME_Part4D_Report.md) explains the encrypted SQLite event store, native callback updates, production-only count and approved unavailable indicators.
- [History and UI](GuardME_Part4E_Report.md) records cancellations, an interrupted countdown, receipt confirmation on both phones after one authorized foreground shake, deletion, recovery, filters, and Settings icons and help. The latest shake used location unavailable. Only three approved cancellations were removed.
- Last verified preferences were Automatic Emergency SMS, Motion Detection, Background Protection and Allow SOS from Lock Screen off. Two contacts remained selected, the compact widget was installed and Test Mode stayed owner-controlled. Older states below are historical.

### Final verification

The Android release APK built successfully. Its SHA-256 is `1E94E20DECD76F8E36156F121F3F7C29C7F709088869623937633300194D9F16`. Package inspection and signature verification confirmed com.example.guardme, version 0.5.0, code 3 and the same certificate as the previous installation. An in-place update succeeded on the Vivo. Android reported build 3 and the existing widget binding afterward. Preferences, contacts and history were left untouched and were not reopened for acceptance testing. Git diff validation passed. Individual event screenshots remain local.

Flutter analysis found no issues and all 122 tests passed, including history snapshots, duplicate and late updates, count recalculation, the 10,000-event dashboard, restricted routes, widget setup and help. Native Kotlin checks passed for 11 detector boundaries, standby timing, Quick Settings launch and authentication, the shared SOS gate, widget requests and SMS receipt handling.

Source review traced widget host checks, visibility, cancellation and authorization to the existing guarded dispatch path. Recording history cannot initiate SMS. Only MainActivity can load or delete history. The receiver updates existing rows on one worker, and the history database is separate from contacts and preferences. No new monitoring service, polling loop or wake lock was introduced. No critical regression was identified. Reviewing the saved screenshots confirmed the existing Home panels, navigation and icon styling. The approved unavailable indicators, live values and two Settings rows are documented in the linked reports.

### Accepted limits

Continuous locked standby shake monitoring remains unreliable on this Vivo due to service interruptions and delayed sensor callbacks. Unlock once after reboot. Launcher compatibility, exact square sizing, widget launch after ordinary process termination, final in-app delivery confirmation for the widget trial, and physical cooldown edge cases remain open. Late carrier callbacks after process termination and locked-screen history privacy were not fully verified on hardware. Other manufacturers, live groups above two and public distribution eligibility for SMS permissions remain unverified. Part 4C.3 is intentionally deferred. Do not begin further phases or authorize more sends from this handoff.

## Historical v0.4.0 finalization

Accept the deliberate SOS paths on the Vivo V2061 with Android 12. The release APK is 0.4.0 (2). See the [finalization evidence](GuardME_Part4C1_Report.md#finalization--v040) for the separate build history and acceptance matrix. F1, F2, F4, F5, F7 and F8 passed. F6 passed with a first-unlock limitation. F3 is deferred for live delivery beyond two phones. A four-recipient automated check passed. One approved shake reached only the selected phone and a separate tile alert reached both phones once each. No automatic retry was observed.

The native focus and overlap guard prevents an interrupted manual countdown from resuming submission. The listener kept sampling past ten minutes and after cancellation, dispatch and cooldown. Direct locked activation and cancellation worked after 15 min 53.769 s unplugged with both monitoring options disabled. A force-stopped package could be launched from the tile on this device. The first unlock after reboot is required before relying on the tile. Other Android versions and vendors still need verification.

Both original contacts were restored. Automatic Emergency SMS and Motion Detection are off. Background Protection and Allow SOS from Lock Screen are on. Sensitivity is High. Test Mode is owner-controlled. No monitoring service or sensor is active. Recheck consent and contacts before any future live alert.

## Historical Part 4B scope and evidence

The latest **Production and Live Physical Testing** update governs Part 4B. It supersedes the earlier simulated acceptance plan. The evidence below comes from real accelerometer input, Android diagnostics, production cellular SMS and the owner's independent checks of two authorized receiving phones. Automated checks are listed separately. Part 4A records the earlier sensor build. Part 4B records the supervised release and follow-up tests. No additional live trials were run for this handoff.

## Part 4B — six passes and one failure

| Profile | Outcome | What happened |
| --- | --- | --- |
| B1 · Foreground cancellation | Passed | The gesture took 503 ms. The countdown appeared 271 ms after detection. Cancel SOS at 1.007 s prevented submission. Neither phone received another SMS. |
| B2 · Foreground dispatch | Passed | A 696 ms gesture opened the modal about 284 ms after detection. After 3.001 s, Android accepted two submissions. Each phone received one SMS with labeled latitude and longitude. This was the first gesture, before B1. |
| B3 · Another app visible | Passed with review | While Calculator was visible, the notification appeared 27–31 ms after detection. Cancel SOS prevented submission. On a separate shake, Review SOS opened the visible 3.001 s countdown. Each phone received one SMS. |
| B4 · Locked on battery | **Failed** | After 322.5 s with the screen off, a shake produced no alert. Android attributed the process exit to `com.vivo.abe`. No listener or service remained. Cancellation was unavailable, so the live send trial was withheld. Neither phone received a message. |
| B5 · Offline foreground | Passed | Wi-Fi and mobile data were off. Cellular SMS remained available. A 541 ms gesture triggered the modal in 280 ms. After 3.000 s, each receiver got one SMS with coordinates. |
| B6 · Ordinary handling | Passed for short trial | At Medium, pickups, set-downs, gentle rotation and walking produced zero alerts or SMS over roughly 188 s of samples. This does not establish a daily false-alarm rate. |
| B7 · Settings and cleanup | Passed | Disabling Automatic Emergency SMS prevented activation despite Android SMS permission. Low, Medium and High reached the detector. Disabling background released the service, notification and wake lock. Disabling motion also stopped sampling. Low and High still need physical calibration. |

**Delivery audit.** B2, B3 and B5 produced six native handoffs and six independently confirmed receipts, with zero reported duplicates. B1, B3 cancellation and a separate manual SOS cancellation produced zero additional submissions. The app recorded delivered states. Fresh versus cached GPS was not independently established. The location-unavailable branch was not exercised in these live sends.

## What to preserve

- **Foreground SOS.** Manual, release-build shake and Quick Settings use the existing three-second countdown and Cancel SOS. Voice and impact have no production activation path.
- **Background SOS.** Detection can start outside GuardME. The notification offers Cancel SOS and Review SOS. Review opens the countdown. The review window expires after 30 seconds. Ignoring or dismissing the notification never authorizes dispatch. Preserve a real opportunity to cancel before any automatic send.
- **SMS and location.** Keep one native dispatcher, user authorization, permission checks, selected contacts, unique event IDs, duplicate prevention, the separate 30-second cooldown and per-recipient results. Preserve fresh, eligible cached and unavailable-location handling. Keep the link-free, single-segment GSM-7 format and labeled coordinates. Preserve the approved wording exactly.

> GUARDME SOS! I might in danger right now. Need help. Contact me now.

- **Stitch interface.** Reuse the current Home AI Guardian Status, Settings cards, icons, controls, navigation and SOS sheet. Home, Safety Features, Location Privacy and Notifications & Alerts were visually checked. Only the controls exercised above have Part 4 behavioral acceptance. Keep diagnostics developer-only and leave Map unchanged.
- **Supervised build.** The release uses `GUARDME_SUPERVISED=true` for bounded timing summaries. One or more eligible selected contacts can receive the same event. The old trial disarm and ten-minute switch timeout are gone. The wake lock still expires. Leave Test Mode under owner control.
- **Quick Settings.** Add GuardME SOS from Android’s tile editor. With the default lock-screen preference off, Android authenticates first. Opt-in permits anyone holding the locked phone to initiate an alert. The isolated Flutter activity shows only countdown, cancellation and general status. It shares no dashboard navigation. Sensitive data stays in credential-protected storage. The SOS tile works independently of motion monitoring.
- **Dispatch safety.** See `SosGate.kt`, `SosTile.kt`, `TileRequest.kt`, `ShakeAlert.kt` and `EmergencySms.kt`. The native gate rejects concurrent attempts, stale authentication callbacks cannot start a new event, and SMS remains subject to the shared persisted cooldown. Do not automatically retry an unknown or failed result.

## Part 4A — sensor acquisition and remaining coverage

| Profiles | Outcome | Evidence and limits |
| --- | --- | --- |
| A1–A2 | Passed | Real movement changed readings near 50 Hz. All four motion/background combinations, saved preferences, Home status and listener counts were checked. |
| A3 | Passed | Sampling continued on Android Home for 62.29 s and in Calculator for 138.96 s. |
| A4 | Passed on USB | Separate screen-off runs exceeded 30, 60 and 180 s. These runs did not establish performance during deep sleep on battery. |
| A5 | Failed | Unplugged 5, 10 and 15 minute trials encountered vendor termination. Android Unrestricted alone also failed. |
| A6 | Partial | Visible and minimized offline sampling passed. The owner reported locked failure. The interrupted capture cannot establish its cause. B5 separately confirms offline foreground SMS. |
| A7–A8 | Open | Later B7 work showed one successful USB-connected Recents swipe and switch cleanup. Original full profiles remain unaccepted, including notification Stop and location independence. |
| A9–A10 | Untested | Force-stop and manual recovery, plus matched monitoring-off/on battery measurements, remain open. |

## Why standby remains blocked

The phone has a non-wake-up accelerometer. Two different failures were observed. Vivo stopped the app in multiple runs. In later tests the service survived, but readings arrived too late for real-time detection.

| Temporary setting during a five-minute comparison | Observed result |
| --- | --- |
| Vivo “Don't restrict background power usage” alone | Notification survived. Session counters recorded two sample gaps and 11 callback pauses over 250 ms. |
| Vivo exception plus Android Unrestricted and a timed wake lock | During 317.974 s of screen-off time, the longest callback pause was 31.122 s. Of 16,328 samples, 3,206 (19.6%) exceeded the detector's 150 ms freshness limit. |

Both comparisons used Automatic Emergency SMS off and no deliberate shake. Neither validates locked cancellation or delivery. The app reported its wake lock held during stalls, but the exact cause remains unresolved. A separate report of disappearance around B7 also remains unexplained. A surviving notification alone cannot prove timely detection. These findings apply to the tested phone and software configuration. Other Vivo models and Android brands remain unverified.

**Historical Part 4B state.** Vivo Smart control and Android Optimized restored. Sensitivity Medium. Motion Detection, Background Protection and Automatic Emergency SMS were off at the end of Part 4B. See the latest acceptance report for the current settings.

## Engineering references

| Area | Files |
| --- | --- |
| Android acquisition, timing, detector and notification | Under `android/app/src/main/kotlin/com/example/guardme/` see `Guardian.kt`, `MotionStats.kt`, `ShakeDetector.kt`, `ShakeAlert.kt`, `MainActivity.kt` and `EmergencySms.kt`. Service declarations are in `android/app/src/main/AndroidManifest.xml`. |
| Flutter controls and confirmation | `lib/features/guardian.dart`, `dashboard.dart`, `more.dart`, `location_settings.dart`, `sms_setting.dart` and `sos/sos_sheet.dart` under the same features directory |
| Dispatch and formatting | `lib/services/sos_coordinator.dart`, `lib/services/emergency_sms.dart`, `lib/services/link_free_sms.dart` |
| Regression evidence | 111 Flutter tests, clean Flutter analysis, 11 Kotlin detector cases, native timing, tile request and SOS gate checks passed. See `test/guardian_test.dart`, `test/sos_test.dart`, `test/link_free_sms_test.dart` and `test/native/`. |

Detailed evidence is in [Part 4A acceptance record](GuardME_Part4A_Report.md) and [Part 4B live trials and battery comparisons](GuardME_Part4B_Report.md).
