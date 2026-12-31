# GuardME Part 6D.7 — Foreground hard-fall integration

> Historical milestone evidence. Scope and pending actions below refer to that stage. See the [official foreground acceptance and limitations](GuardME_Part6D_Official_Finalization_and_GitHub_Backup_Report.md).

## Scope

Work continues from fbd904a in the isolated Part 6D worktree. [Part 6D.6](GuardME_Part6D_6_On_Device_Replay_Physical_Verification_and_UI_Fix_Report.md) established physical sensor acquisition around 51.68 Hz, three accepted replay countdowns, eight non-activations, two cancellations, a completed simulation and one real shake simulation. No real fall was staged. The optimized FallEpisode, SensorSession, original detector, thresholds and sampling configuration are unchanged.

## Authorization and coordinator

The old implementation required Test Mode in the monitoring session, Flutter candidate handler, sheet, coordinator and both SMS layers. A live session now needs the required hardware, existing Automatic Emergency SMS consent, selected contacts, a foreground unlocked activity and a separate confirmation explaining missed and accidental activations. The switch defaults off. A mode transition disarms the session. The ordinary test toggle cannot arm a live session.

The live listener captures eligibility when registered. Only a new candidate in the active session can reserve the shared gate. ImpactTicket retains that origin until closed. An accepted reservation must be claimed and become visible within three seconds. The sheet checks mode and configured duration before starting the cue. Cancellation, lost focus, invalid policy and teardown invalidate authorization. Other sources share the same exclusion and cooldown mechanisms.

The coordinator checks the saved mode, consent and intersection of original and still-selected recipients. The dispatcher checks the current normalized phone and contact ID again after location work. The Android boundary requires an impact source and matching foreground ticket, elapsed countdown and single event ID. It rejects mixed trigger flags, debug builds, expired tickets, stale callbacks and new events sharing the same ticket. Existing permission, radio, default SIM, wire format, segment limit, cooldown and event/phone deduplication checks remain. The existing location timeout, authorized last-known fallback, encrypted cache, SMS template, pending intents and delivery reconciliation are retained. History stores source and outcome without raw motion samples. One live event with at least one successful send counts once. Simulation, cancellation and rejected motion do not increment Alerts Sent.

The separate 6D.6 instrumentation targets its pinned build. A package visibility query lets this release deny live fall monitoring and submission if that harness is present. The package name in the manifest grants no activation route. Test sessions retain simulation origin even if the user changes settings. The normal APK contains no instrumentation component, broadcast or control for injecting samples or starting a drill. As with any Android app, the signing key and device integrity remain trusted.

## Home layout

The previous IntrinsicHeight row used estimated text dimensions before FittedBox scaled labels. It left unused space below the status labels. The existing Home scroll viewport ended above the navigation bar, cutting into the moving arrow. A Flutter Table measures each tile at its allocated width and stretches the row to the tallest laid-out child. The 8 dp column gaps, icons, labels, typography and corner radii remain. Compact tile padding changed from 5 to 4 dp, inner gaps from 4 to 2 dp, header gap from 10 to 5 dp and section padding from 8 to 5 dp. SOS gaps changed from 8 to 5 dp without resizing the primary button. The existing 14% bounce keeps an 8 dp travel allowance. Large text can still wrap the layout into two or one columns and the page scrolls.

## Preservation

No changes to voice enrollment, MFCC/DTW, negative references, motion thresholds, SMS provider, map providers, location storage, existing history or background services. The five encrypted references remain in app-private storage without extraction. No background or screen-off fall activation was added. The production detector and historical comparison code are retained. APK artifacts, credentials, contact records and raw phone captures stay outside the backup.

## Thesis summary

GuardME uses an **offline multi-stage smartphone-motion-based hard-fall detection algorithm using synchronized accelerometer and gyroscope measurements, impact assessment, rotation analysis, post-impact movement assessment, and false-positive rejection**. The accelerometer measures motion including gravity and the gyroscope measures angular velocity. The foreground monitor requests both streams at 20 ms intervals and pairs measurements by monotonic sensor time. It discards stale evidence and resets interrupted windows. A state machine evaluates reduced gravity, impact, rotation, orientation change and subsequent movement. The detector suppresses isolated spikes, repeated shake-like movement and incomplete sequences. Conservative gating reduced exploratory synthetic positive detections from 3/8 to 1/8. These small fixture counts cannot estimate sensitivity in people.

A qualifying episode requests a single reservation from the shared emergency coordinator. The original countdown lets the user cancel. Test Mode records simulations. Live operation requires explicit opt-in, an eligible foreground session, SMS consent, matching trusted contacts and the existing Android dispatch checks. The dispatcher uses the default SMS subscription and existing location fallback. Android transmission results, delivery callbacks and independent recipient confirmation represent different outcomes.

Physical monitoring established acquisition and synchronization on the Vivo V2061. On-device replay exercised supported synthetic sequences through the production detector to the SOS sheet. A controlled SMS drill can test downstream integration without reproducing a fall. None of these qualifies human-fall recognition. Falls can lack the expected characteristics, a dropped phone can resemble a fall, and ordinary motion can remain ambiguous. This optional experimental feature has no medical or clinical validation. Background and locked-screen fall monitoring remain pending Part 6E.

## Release and physical review

The signed, non-debuggable internal release is com.example.guardme 0.5.0 (build 3). The APK is 56,574,109 bytes, 180,248 bytes above 6D.6. The final build took 305.3 seconds. SHA-256 is `092f3d40b249753723a45aeec2c7d16a1ce529b7f3f0c16c220d98716407553b`. Signing certificate, SDK levels, package identity and permissions match the prior release. The known Android debug signing identity and example package remain unsuitable for public app distribution.

The compatible in-place update succeeded on the Vivo V2061. The initial normal build (a582d134) and final corrected build both matched their installed base APK digests. Only the three Flutter libapp.so entries changed between these normal builds. Before the successful retry, the phone displayed the failed drill in Recent Alerts, unchanged analytics, simulation mode, Hard Fall and Motion off, Background Protection off and Voice inactive. No countdown or GuardME sensor registrations remained. The temporary APK and replay package were absent. The existing selected contact, 2 Alerts Sent, 1 Safe Arrival, previous simulation and settings remained visible. No app uninstall, data clear or voice re-enrollment occurred. The harness package was absent.

|6D.6|6D.7 light|6D.7 dark|
|---|---|---|
|![Before](docs/part6d7/before67.png)|![After](docs/part6d7/after67.png)|![Dark](docs/part6d7/dark67.png)|

Crops start at device y=245. At normal 1080 × 2400 and 440 dpi, the panel spanned roughly y=41–507 before and 41–408 after, a 99 physical pixel reduction. Tile fills matched across all four columns, approximately y=168–485 before and 146–394 after. The red centerline of SOS moved from y=544–1248 to 437–1141, 107 pixels higher with the same 705 pixel span. The visible arrow fill formerly reached the navigation boundary at y=1829 and was cut off. The new sample ended near y=1756. Even another 0.14 × 48 dp × 2.75, about 19 pixels, fits in the remaining gap. Light and dark widget tests sampled the whole animation at 50 ms intervals using the bundled font. On the phone, tapping the arrow opened Safety Analytics. Dark mode was checked on the phone and light mode restored. Enlarged and narrow layouts were exercised in widgets without changing the phone’s global accessibility settings.

The Settings switch registered both physical sensors at a requested 20,000 µs interval and zero batching. The Home indicator reported Monitoring - Test on fresh pairs. Turning the switch off released both registrations. The prior device replay matrix, sound and cancellation evidence was reused. The revised Test Mode impact sheet and cancellation were covered by widget tests. No new physical shake or fall was requested.

## Automated checks

|Verification|Passed|
|---|---:|
|Flutter suite including dark, enlarged, arrow, impact, consent and recipient cases|354|
|Existing native checks|194|
|Python tooling|7|
|Original detector suite|1|
|Synchronized sensor and lifecycle cases|27|
|Asserted optimized replay cases|62|
|Shared impact ticket cases|13|
|Internal release checks|13|
|Foreground release checks|10|
|Total|681|

Final results were 681 passed, zero failed, skipped or interrupted. Analysis and Git whitespace checks were clean. The 14 exploratory cases, repeated focused runs and device observations are excluded. The final count includes two new tests for the live heading. A test formatting lint was corrected before the final run. The earlier UI-only exclusion check required unchanged Android bytecode. The updated [verifier](test/device66/verify_foreground.py) uses the pinned 6D.6 artifact, signature, permissions, package inventory, manifest and compiled gate markers for the intentional native changes. These checks replace the earlier five APK checks in the total.

The first Flutter run had 346 passes and six failures. Awaiting an asynchronous policy update delayed unrelated saves. Restoring the existing nonblocking notification timing fixed the affected flows. The initial two arrow tests used the test runner’s square font. Loading the real app font reproduced the intended measurement. All 33 focused cases and the full suite subsequently passed. The manifest tool prints raw and decoded values on one line. The verifier now checks the single attribute and its parent element.

## Controlled trial protocol

The owner confirmed one private, consenting contact aware of the test and reported that the TNT promo had expired with no extra regular load. The owner expressly authorized one attempt despite that limitation. Successful delivery cannot be assumed. The Vivo showed Automatic Emergency SMS on, default TNT SIM 1, SMS permission granted, a three-second timer and Test Mode on. The drill checks readiness and cooldown again. The original approval covered only that attempt.

The temporary same-signed build is separate from production. It has no sensor injection. A review dialog shows the selected recipient and requires an explicit user action. The drill reserves a one-use ticket under the original gate without claiming a sensor detection. It uses the impact sheet, countdown, location, coordinator, shared native handoff and callback reconciliation. Only one destination and a message starting with “GUARDME TEST - NO EMERGENCY.” are eligible in this temporary build. A separate fallDrill history label survives restoration. The drill cannot qualify the live sensor origin check or genuine human-fall accuracy.

## Initial authorized live attempt

On 31 December 2026 the owner started the drill. The owner confirmed the audible cue and completed countdown. The temporary release passed analysis, 125 focused mocked checks, 13 internal APK checks, signing and manifest comparison, and checks for the one-use control, test header and replay separation. Its installed digest was `1dba01fc97c07d7a00b83ac801a66815519668dc8029317104779d9b25319d6d`. Temporary overlay lint findings were corrected before compilation. These focused results are separate from production totals.

|Evidence|Result|
|---|---|
|Source|One owner-confirmed Hard Fall integration test. No fall or replay event|
|Authorization|Consent, selected private recipient, SIM, readiness, shared reservation and countdown passed. Android received the submission.|
|Countdown|Original three seconds, audible cue confirmed by owner, completed|
|Location|History recorded device location. No coordinates stored in this report.|
|Recipient 1|Initially unconfirmed. Late Android sent callback reported modem error code 16. Final history status Failed.|
|Delivery callback|No successful delivery report. Zero confirmed deliveries.|
|Recipient confirmation|Owner reported no confirmed receipt.|
|Duplicate events|One history entry, one recipient, zero observed duplicates and no retry|
|Safety Analytics|2 Alerts Sent and 1 Safe Arrival before and after|
|Test Mode|Restored when the sheet closed. Checked on the phone.|

The callback identifies a modem error. The lack of a promo or load could be relevant, but the available evidence does not establish a billing cause. Existing callback reconciliation changed the original unknown result to Failed without another submission. No delivery acceptance is claimed. A future attempt requires fresh authorization and should wait for confirmed SMS service and load. Do not repeat the trial automatically.

### Defect found during the drill

The shared heading still categorized all non-manual triggers outside its old Voice and Shake branches as simulations. That incorrect presentation conflicted with the real live attempt. History, the one-use confirmation and live sheet body and the late Android sent callback distinguished this from a simulation. The production fix now explicitly distinguishes live impact alerts, disabled messaging and simulations. Two new mocked impact sheet tests verify the live and simulation labels both during and after countdown. The corrected heading was subsequently verified during the separately authorized retry.

## Controlled retry — delivery acceptance passed

On 31 December 2026, the owner started one separately authorized retry on the Vivo V2061 after reloading TNT. The owner reconfirmed the private recipient’s consent and approved the temporary build, then explicitly authorized the single attempt immediately before the on-phone review. The previous failure remained closed. No other countdown or submission was pending.

The phone initially matched checkpoint 555bd26. The production release intentionally excludes the drill. The previous one-use authorization stayed consumed. A temporary same-signed build used a new one-use authorization and the same coordinator, recipient checks, default TNT SIM 1, SMS permission, Automatic Emergency SMS consent, cooldown and duplicate guards. No synthetic sensor input, real fall or automatic retry occurred. The two focused heading tests and 13 internal APK checks passed. The signer, manifest, one-use guard, message header and separation from replay were verified. The original 681-check suite was not repeated. Temporary APK SHA-256 was `6aae6dfe994906a08e26f100e8eee9cd507e6680fb4a0e63cfe029a64cc3f955`.

|Evidence|Observed result|
|---|---|
|Activation and presentation|Hard Fall integration test in the shared SOS sheet. Owner confirmed REAL SMS · HARD FALL SOS, audible cue and available Cancel SOS control.|
|Countdown|Three seconds completed. Owner observation and history agree.|
|Transmission|One live test attempt to one selected recipient. GuardME reported 1 of 1 sent.|
|Android sent callback|Successful. Recipient 1 marked Sent.|
|Android delivery callback|Successful. One confirmed delivery recorded.|
|Independent receipt|The owner relayed the trusted contact’s confirmation of exactly one message.|
|Message and location|Recipient confirmed the GUARDME TEST - NO EMERGENCY. heading, GPS coordinates and timestamp. History recorded device location. Fallback was unnecessary. No personal details or coordinates are reproduced here.|
|History|One new Delivered entry for the integration test. The earlier Failed entry remains separate. Both persisted after reinstalling the normal release.|
|Analytics and duplicates|Alerts Sent increased once from 2 to 3. Safe Arrivals remained 1. No duplicate message or duplicate event observed.|

The restore check rejected an older local APK before installation. The saved production APK was then restored in place and the installed SHA-256 matched the original `092f3d40b249753723a45aeec2c7d16a1ce529b7f3f0c16c220d98716407553b`. Test Mode was on, Hard Fall and Motion were off, Voice was inactive, Background Protection was off, and no countdown, active GuardME sensor subscription or microphone use remained. The temporary drill control and package were absent. The encrypted enrollment stayed in app-private storage without re-enrollment. No production source changes were retained.

This passes controlled SMS delivery acceptance for one consenting recipient. Genuine human-fall recognition accuracy remains unverified.

## Recovery and publication

Local branch `feature/part-6d7-foreground` preserves the earlier checkpoints and the Part 6C acceptance tag. Implementation 78301ed, manifest verification 8245534 and live label correction 4605118 precede this final report. The separate drill overlay was never committed. The installed test build was replaced in place and its standalone host APK removed. A consumed one-use flag in private storage has no production handler. No previous history or app data was cleared.

The candidate review covered tracked files since the accepted 6C tag, sensitive filename patterns, common credential and phone-number patterns, and visual review of the new cropped screenshots. Screenshots show generic counts and SIM readiness without contact identity, phone numbers, private locations or message history. Local map configuration, APKs, signing materials, private voice samples and device data are excluded. This is a scoped local review. No publication or public release is authorized. The original checkout retained its 50 pending paths and statuses.

**Official disposition** — Controlled delivery passed. The owner accepted 6D.0–6D.7 on 31 December 2026. The foreground recovery tag is `part-6d-foreground-integration-accepted`. The first failure is retained above. Part 6E has not started.
