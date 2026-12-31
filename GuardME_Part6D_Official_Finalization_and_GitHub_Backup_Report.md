# GuardME Part 6D — Official finalization and GitHub backup

**Accepted on 31 December 2026 for foreground integration.** The owner accepted Parts 6D.0–6D.7. A controlled, explicitly initiated drill reached one consenting recipient. No person fell during testing. The work establishes that the components operate together in the tested conditions. It does not establish human-fall sensitivity, clinical validity or background reliability.

## What was accepted

|Stage|Evidence and decision|
|---|---|
|[6D.0](docs/part-6d-handoff.md)|Assessed the original detector and UI against the accepted 6C baseline. Preserved the historical implementation for comparison.|
|[6D.1](GuardME_Part6D_1_Sensor_Qualification_and_Lifecycle_Verification_Report.md)|Qualified synchronized motion input, bounded storage and restart behavior. Subsequent Vivo measurements confirmed acquisition.|
|[6D.2](GuardME_Part6D_2_3_Algorithm_Optimization_and_False_Positive_Verification_Report.md)|Bounded low-gravity, impact, turn, observation and recovery windows within a single episode.|
|6D.3|Rejected the designated ordinary and shake conflicts. Retained conservative misses and unresolved ambiguities in the benchmark record.|
|[6D.4](GuardME_Part6D_4_5_UI_Restoration_and_Guarded_SOS_Integration_Report.md)|Restored the original optional switch between Voice and Motion, original icon and Guardian status.|
|6D.5|Connected the detector to the shared SOS reservation, original countdown and simulation workflow.|
|[6D.6](GuardME_Part6D_6_On_Device_Replay_Physical_Verification_and_UI_Fix_Report.md)|Verified the detector-to-sheet path with on-device replay, a physical shake and real sensor acquisition. Equalized card backgrounds.|
|[6D.7](GuardME_Part6D_7_Live_Hard_Fall_SMS_and_Finalization_Report.md)|Enabled guarded live foreground authorization, compacted the four cards, corrected the live heading and verified one controlled delivery after the first attempt failed.|

Historical reports describe the controls present at each stage. In particular, the simulation-only restriction in 6D.5 was replaced for eligible real foreground events in 6D.7. Synthetic replay remains isolated.

## Signal processing and decision criteria

The system is an offline multi-stage smartphone-motion-based hard-fall detection algorithm. The accelerometer measures three-axis acceleration including gravity. The gyroscope provides angular velocity in radians per second. Neither measures injury. The application requests one sample per stream every 20 ms without batching. Two queues hold at most eight vectors each. Processing advances only through the earlier of the streams’ latest monotonic timestamps. Gyroscope samples win ties, preventing an acceleration from using a future rotation. Measurements older than 200 ms or gaps over 120 ms interrupt continuity. A stopped session cannot transfer evidence to a new one.

The detector divides the acceleration magnitude by 9.80665 m/s². A low run below 0.62 g needs at least three observations over at least 80 ms. A prolonged low run is rejected. An impact of at least 2.6 g must occur within 550 ms of the last qualifying low sample. The integrated angular-velocity vector gives a turn proxy with a 0.65 rad threshold. The turn is relative and does not determine absolute body posture. Post-impact observation requires 900 ms of continuous quiet within 2,400 ms, including spin at most 0.35 rad/s, acceleration between 0.8 and 1.2 g and change at most 0.14 g. Separate impacts, recognized hard shakes and invalid windows can invalidate a candidate. Recovery prevents repeated output from the same episode.

|Synthetic comparison|Original|Optimized|
|---|---:|---:|
|Supported traces matching expected count|8/8|8/8|
|Ordinary traces with unwanted output|3/19|0/19|
|Shake conflicts across sensitivities|3/3|0/3|
|Exploratory positives matching full count|3/8|1/8|
|Open ambiguous traces with output|4/6|2/6|
|Missed requested events including a second event|5/17|7/17|

The 76-trace comparison measures selected inputs, not population rates. The isolated original control did not include the older application's external shake precedence. Reduced conflict came at a cost. A genuine fall may lack unloading or sufficient turn, and continued movement may prevent quiet confirmation. A rotating phone drop or an incomplete shake following a fall-like onset can still qualify. No thresholds were adjusted during finalization.

## Evidence from the Vivo V2061

1. **Physical acquisition.** Short device snapshots measured approximately 51.678 Hz for each stream and mean nearest timestamp separation of 4.865 ms. These are sensor timings. They cannot establish long-term power use or callback reliability.
2. **Synthetic replay on the phone.** Eleven executions covered ten fixtures. Three qualifying sequences each reached a single visible countdown. Eight negative or ambiguous sequences never opened one. Two cancellations and one completed simulation were observed. Decision times were 940 and 2,020 ms after fixture impact. The original sheet appeared automatically via the real channel and coordinator.
3. **Physical gesture.** One familiar shake with both monitors active produced one Shake SOS simulation. It was allowed to complete. The shared cancellation control was physically exercised on the fall sheet.
4. **Live dispatch.** A separately approved, one-use build let the owner review one recipient and start an explicitly identified integration test without a dangerous movement. No sensor sequence was converted into a live trigger. This tests the downstream workflow separately from the genuine sensor-origin requirement.

### Live acceptance evidence

The first controlled attempt completed its countdown. Android initially reported an uncertain outcome and later returned modem error 16. History reconciled it to Failed. The owner reported an expired promotion and no regular load. The error does not establish that billing caused the failure.

After reloading the TNT SIM, the owner separately authorized one retry. The owner confirmed the live Hard Fall heading, audible cue, available Cancel SOS control and completed three-second countdown. The shared dispatcher attempted one SMS for the selected private contact. Android returned one successful sent callback and one delivery confirmation. Independently, the recipient confirmed through the owner that exactly one test message arrived with GPS coordinates and a timestamp. No duplicate or automatic retry occurred.

History retained the failed attempt and added one Delivered integration test. Alerts Sent increased from 2 to 3. Safe Arrivals stayed at 1. Device location was available. The location fallback was preserved but was not needed for that delivery. The temporary build was removed. The original verified production APK was restored in place and matched its saved checksum. The owner’s private message, coordinates and recipient details are excluded.

## Guardian layout on the phone

|Measurement|Before|After|
|---|---:|---:|
|Guardian section height|467 px|368 px|
|SOS position|Original|107 px higher|
|SOS diameter measured through the center|705 px|705 px|
|Columns at normal size|4|4|
|Equal backgrounds|Yes|Yes|
|Bouncing arrow|Cropped|Fully visible|

[Before](docs/part6d7/before67.png) · [After](docs/part6d7/after67.png) · [Dark](docs/part6d7/dark67.png)

The tallest rendered tile sets the row height. Compact spacing freed room for the original animated control. Larger text can use fewer columns and scrolling. The owner accepted the normal four-column layout. Finalization changed no application UI, detection logic, thresholds, permissions or dependencies.

## Independent final regression

The final laptop run used the source at `f3fd4e1` with the same internal provider configuration. The Flutter suite used one worker. Native compilation, detector checks, tooling, release compilation and APK verification ran in sequence. No new SMS, live enrollment, phone movement or device replay was required.

|Checks|Passed|
|---|---:|
|Flutter regression tests|354|
|Existing native checks|194|
|Original fall suite|1|
|Sensor session and lifecycle|27|
|Asserted detector comparisons|62|
|Impact authorization and exclusion|13|
|Python tooling|7|
|Internal APK checks|13|
|Foreground package and replay isolation checks|10|
|Total|681|

Flutter analysis reported no issues. No failed, skipped or interrupted checks in the completed run. The 297 native checks include the original suite as one unit. Only eight supported, 19 ordinary, 30 control and five validation rows count toward the 62. Eight probe and six open cases are retained as observations. This matches the prior counting convention. Device evidence, source audits, diff checks and independent artifact comparisons are additional evidence outside that total.

The regression surface includes permission, consent, selected contacts, recipient outcomes, location fallback, manual and automatic SOS, widget and Quick Settings entry, cancellation, cooldown, encrypted persistence, history, analytics, Safe Arrivals, navigation, Safety Score, responsive UI, voice enrollment and microphone lifecycle. No change to app sources, packaged assets, build declarations, dependencies or detector fixtures was needed for acceptance.

## Release artifact

The independent build took 430.8 seconds. The accepted and rebuilt archives are each 56,574,109 bytes. Package `com.example.guardme` is version 0.5.0, code 3, non-debuggable. The verified native targets include arm64-v8a, armeabi-v7a and x86_64.

|APK|SHA-256|
|---|---|
|Physically accepted and installed|`092f3d40b249753723a45aeec2c7d16a1ce529b7f3f0c16c220d98716407553b`|
|Independent final build|`061fb7707b04131ea5c632a3ab8cb5cc5e460347993949020bc8128faf2848c8`|

The archives are different. A byte comparison isolated every difference to the 8,192-byte APK signing block beginning at byte offset 56,555,916. The entire prefix and ZIP directory suffix matched. Both signatures verified with the same certificate. All 130 entries in the same order matched byte for byte after extraction, including DEX, every executable library, assets, resources and the merged manifest. This establishes matching application payloads without assuming why the signing metadata varied. No reinstall was necessary.

The manifest comparison found the same 12 permission entries, including the generated internal receiver permission. The original microphone, network, coarse and fine location, foreground service, location and special-use service, notification, SMS and wake-lock declarations remain. No new background microphone or reboot permission was added. The service, widget, tile and receipt components remain. Release mapping and DEX checks located the synchronized detector, impact gate, Motion, Voice and SMS integration. No legacy model assets, obsolete diagnostic microphone channel, historical voice diagnostics, temporary drill entry points or replay instrumentation were found. The package visibility query names the development harness so that live fall monitoring can reject it.

The phone retained the accepted digest. Home showed simulation mode, optional motion and fall monitoring off and Voice inactive. No countdown, replay package, active GuardME sensor registrations or ongoing microphone capture were observed. No physical test or app data mutation was needed for this audit.

The release is a private internal Android build. Its example package identity and debug signing certificate remain blockers to public app distribution. The GitHub backup contains source and tests. It excludes APKs, provider configuration, keys and enrollment. Do not use a public source checkout as a substitute for the local signing and data recovery process.

## Preservation and recovery

The [preservation record](docs/part-6d-preservation.md) describes both private archives and the original checkout. Its 27 modified and 23 untracked files remain outside the accepted source. The reference detector and tests were retained. The accepted Motion service is preserved, with only a read-only sensitivity accessor added to Guardian.kt. Background microphone, reboot and other experimental implementations stay in the private recovery set. The original working branch was never pulled, merged, reset, staged or cleaned.

Personalized foreground voice recognition remains limited to the qualified Tulong enrollment with three encrypted positive references and two encrypted negative references. Wind, competing speech and other speakers can lead to inconsistent recognition. Registration and encrypted-storage tests do not qualify every phrase or speaker. No re-enrollment or template extraction was performed.

## GitHub backup and verification

- Repository [ItzzyChanie/GuardME](https://github.com/ItzzyChanie/GuardME), branch [main](https://github.com/ItzzyChanie/GuardME/tree/main).
- Acceptance reference [part-6d-foreground-integration-accepted](https://github.com/ItzzyChanie/GuardME/tree/part-6d-foreground-integration-accepted). [Changes since 6C](https://github.com/ItzzyChanie/GuardME/compare/part-6c-foreground-accepted...part-6d-foreground-integration-accepted).
- Verified parent [aaff98f](https://github.com/ItzzyChanie/GuardME/commit/aaff98fad87923fcb4c4dad283ae7b6f9024c2b9). The initial independent fetch matched all 14 previously recorded remote tags, including their peeled targets.

A single reviewed snapshot preserves the accepted parent and omits intermediate development history. Publication differences from the verified local source are documentation and removal of the literal keystore password from the historical instrumentation signing command. The test harness targets a historical build. No temporary live drill is published.

The verification record is kept separately from the commit it identifies. Compare the freshly fetched main commit, annotated tag object, peeled target, parent, tree and full tracked file list with the local candidate. Compare all previous tags with their pre-publication values. The private receipt records the resulting IDs without embedding a self-referential hash in this report. To inspect the accepted tree after future changes to main, use the tag.

## Remaining work

Part 6D closes the approved foreground scope only. Long-duration battery behavior, real-world false-alarm rates, human-fall recognition, cross-app monitoring, screen-off and locked-screen reliability remain open. The [Part 6E handoff](docs/part-6e-handoff.md) proposes an assessment of existing services and lifecycle transitions. Wait for separate authorization before starting Part 6E.0.
