# GuardME changelog

## Part 6D accepted on 31 December 2026

- Restored the optional foreground Hard Fall Detection switch and four aligned Guardian cards. The compact layout retains the primary SOS size and makes the animated arrow visible.
- Synchronized motion streams and bounded the original detector’s decision windows. Preserved the original detector as a comparison control. Documented missed exploratory cases and ambiguous phone drops.
- Integrated impact requests with the existing visible countdown, cancellation, live authorization, cooldown, deduplication, history and analytics. Corrected the live heading and kept synthetic replay isolated.
- Retained the failed modem-error-16 drill. A separately approved retry after a TNT reload produced one confirmed send, one Android delivery confirmation and independent confirmation from one recipient.
- See the [official report](GuardME_Part6D_Official_Finalization_and_GitHub_Backup_Report.md) for evidence, limits and preservation checks.

## Part 6C accepted on 30 December 2026

- Added opt-in personalized foreground recognition using MFCC and DTW, encrypted enrollment, adaptive segmentation and negative reference matching.
- Connected recognized events to the existing visible SOS sheet, audible countdown, cancellation, SIM and SMS checks, history and analytics. Test Mode cannot turn a running simulation into a live send.
- Verified one cancellation and one live send on Vivo V2061. Three spoken attempts produced one live event. The intended recipient confirmed one SMS via the owner. Android delivery was unconfirmed.
- Scope and verification details are in the [Part 6C report](GuardME_Part6C_8_Live_Voice_SMS_and_Finalization_Report.md). Hard-fall and background voice activation remain outside this release.

## Part 6B.1 — Accepted 26 December 2026

- **A** restored compact Home and SOS spacing, animated navigation to Safety Analytics, right-aligned Guardian status, responsive tiles and accessibility refinements.
- **B** restored expandable monitoring guidance, Android app settings navigation, notification feedback and refreshable SMS readiness with unknown states and the load reminder.
- **C** restored channel-aware shake countdown audio, default SIM slot and carrier hints, an explicitly confirmed external Messages draft, the shorter link-free SOS template, 155 GSM-unit and single-segment checks, a bounded shake service recheck and per-recipient results with late callback reconciliation.
- The owner confirmed the four activation methods and all applicable physical checks, including controlled live SMS, on Vivo V2061 (Android 12). Clean analysis, 269 Flutter tests, eight Kotlin checks and 13 internal package checks passed. No new permission was added.
- [part-6b1-accepted](GuardME_Part6B_1_Restoration_Report.md) includes tested source `9df1a4d` and acceptance documentation. Public release is deferred. Voice, impact and automatic background dispatch remain outside this build.

## Parts 6A and 6B — Accepted 26 December 2026

- `part-6a-accepted` adds manual Safe Arrivals, encrypted timestamp history, individual deletion and confirmed clearing. Analysis, 242 Flutter tests and seven Kotlin checks passed.
- `part-6b-accepted` improves late SMS reporting, duplicate-safe history counts, modem and unknown-result labels, countdown visibility and the Home load reminder. Analysis, 251 Flutter tests and seven Kotlin checks passed.
- Both internal APKs passed package checks. The owner passed the focused Vivo V2061 checklist on the combined build in Test Mode. Earlier live receipt through all four paths is recorded separately in the [report](GuardME_Part6A_6B_Finalization_Report.md).

## Part 5G — Accepted 24 December 2026

- Part 5 is closed. Recovery tag `part-5g-accepted` includes the final UI and device-tested functionality. Public distribution remains on hold.
- The owner completed and approved the final physical checklist on the Vivo V2061, including the updated UI. Active navigation remained outside this checklist.
- Flutter analysis, 237 Flutter tests and seven native checks passed. The [acceptance report](GuardME_Part5G_Report.md) separates device acceptance from public release readiness and records the permissions and API key review.

## Parts 5F and 5F.1 — Accepted 24 December 2026

- The owner accepted the floating environmental sheet and search improvements after confirming faster searches on the Vivo V2061.
- Flutter analysis passed and all 227 tests passed. The [acceptance report](GuardME_Part5F_Report.md) records device timings and the deferred active navigation check. Recovery tag `part-5f-accepted`.

## Part 5E — Accepted 24 December 2026

- The owner accepted the environmental estimates, route comparison and UI refinements, including score colors, daily tips and navigation changes.
- Flutter analysis passed and all 218 Flutter tests passed. The [acceptance report](GuardME_Part5E_Report.md) records the tested Vivo V2061 release and the limits of the estimates. Recovery tag `part-5e-accepted`.

## Part 5D — Accepted 23 December 2026

- The owner accepted nearby facility search, environmental data collection, heading improvements and limited offline support on the Vivo V2061. All 206 Flutter tests passed.
- The [acceptance report](GuardME_Part5D_Report.md) distinguishes device checks from simulated tests. The [regional pilot](GuardME_Part5D_Regions.md) and [distribution assessment](GuardME_Part5D_Distribution.md) document remaining evidence gaps. Recovery tag `part-5d-accepted`.

## Part 5C — Accepted 23 December 2026

- The owner confirmed all manual routing and navigation tests passed on the Vivo V2061. The [acceptance record](GuardME_Part5C_Report.md) includes the accepted limitations.
- Walking and driving use openrouteservice Standard. Motorcycle directions use Geoapify Free. The foreground map shares route selection, GPS progress, phone-heading controls and controlled recalculation across modes.
- Flutter analysis passed, all 176 Flutter tests passed and six native Kotlin check programs passed. The [handoff](GuardME_Part5C_Handoff.md) documents private setup and recovery with `part-5c-accepted`.

## v0.5.0 — 22 December 2026 · Android build 3

- Added a resizable Android home-screen SOS widget and setup guidance with optional launcher pinning.
- Routed unlocked widget taps through the existing guarded countdown, cancellation, SMS and location workflow. One approved offline trial reached both selected phones once each using cached location. The [widget report](GuardME_Part4C2_Report.md) records launcher and acceptance limitations.
- Added encrypted local emergency history for manual, shake, Quick Settings and home-screen widget SOS, including late SMS reports.
- Connected Alerts Sent and Recent Alerts to retained events. Marked unsupported danger and arrival metrics unavailable.
- Added View All, method and date filters, details and confirmed history deletion.
- Restored matching Safety Features icons and added scrollable lock-screen and widget help.
- Alerts Sent counts each retained production event once after at least one successful SMS send. Recipient delivery is reported separately.
- The owner accepted prior physical evidence with the [documented limitations](GuardME_Part4_Handoff.md). No physical tests were repeated for finalization. Persistent Notification SOS (Part 4C.3) remains deferred.
- Continuous shake detection during locked, unplugged standby remains unreliable on the tested Vivo.

## v0.4.0 — 21 December 2026

### Added

- Added Android accelerometer monitoring with three sensitivity levels, optional foreground service, notification stop control and status based on recent samples.
- Added foreground Shake-to-SOS and a background notification that requires review before a countdown can start.
- Added the GuardME SOS Quick Settings tile with a restricted confirmation activity, cold start, optional lock-screen access and an authenticated fallback. Lock-screen access is off by default. Anyone holding the phone can trigger SOS when this option is enabled.

### Changed

- Manual, shake and tile alerts share the existing coordinator, encrypted contact and location policies, production message and SMS dispatcher. All eligible selected contacts are supported. A 30-second cooldown applies to new events across triggers.
- Removed the supervised two-recipient requirement and automatic motion shutoff on completion, cancellation and the former ten-minute timeout. The wake lock remains bounded.
- Delayed countdown start until the confirmation screen is visible. Losing focus invalidates the current manual send. Overlapping alerts and cooldown attempts receive feedback without queuing a retry.

### Limitations

Physical finalization on Vivo V2061 (Android 12) confirmed monitoring past ten minutes, live single- and two-recipient delivery, restricted lock-screen controls, unplugged tile activation after about 16 minutes, recovery after force-stop, and duplicate blocking. Unlock once after reboot. Live delivery to larger groups and testing on other devices remain pending.

The Vivo V2061 running Android 12 can stop monitoring in standby or delay accelerometer callbacks. The tile requires deliberate interaction. See [the physical acceptance report](GuardME_Part4C1_Report.md) and [engineering handoff](GuardME_Part4_Handoff.md) for the scope and evidence.
