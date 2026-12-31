# GuardME Part 6D.6 — Vivo V2061 verification and Guardian layout

> Historical milestone evidence. Scope and pending actions below refer to that stage. See the [official foreground acceptance and limitations](GuardME_Part6D_Official_Finalization_and_GitHub_Backup_Report.md).

Device session on 30 December 2026, Manila time. Work continued from ffdefe6 on local branch test/part-6d6-replay in GuardME_6D1. The original checkout and its 50 pending changes stayed separate.

## Findings and scope

The earlier release established the switch, hardware subscriptions, simultaneous monitoring and teardown. Mocked bridge tests left the device path from sensor input to a visible countdown unproven. On the Vivo, three accepted synthetic sequences each produced one automatic Hard Fall Detection countdown through that path. Eight negative or ambiguous executions produced none. The owner heard the cue and cancelled. A second cancellation was followed by a successful completion on retry. One real shake produced one completed Shake SOS simulation. No live SMS was sent.

The replay demonstrates integration on this phone. Human-fall sensitivity, real-world false-positive rates, discrimination of arbitrary phone drops, locked-screen operation and sustained power use remain unverified.

## Isolated replay

The installed 6D.4/5 APK was used directly for replay. The separate same-signed Android testOnly instrumentation package dev.guardme.replay targeted com.example.guardme. [Replay.java](test/device66/Replay.java) and [build script](test/device66/build.ps1) are development files tied to that build's R8 mapping. No app screen, service, receiver, provider or exported replay control was added.

With the foreground activity interactive, unlocked, in Test Mode and opted in through the normal switch, the harness interrupted and reconciled monitoring on the main thread. It detached the new production listener from hardware before the first pair and required a zero pair count. A temporary accelerometer callback supplied an Android SensorEvent carrier. The harness replaced the sensor, timestamp and three values for each dispatch, then restored the carrier and unregistered on exit. Live measurements were excluded from that session.

Existing benchmark patterns used gyro first in rad/s and acceleration including gravity in m/s². Each pair was mapped to elapsedRealtimeNanos at origin plus 20 ms per index. Dispatch waited until due. The stale case deliberately held delivery for at least 201 ms. No threshold, expiry or observation window changed.

The production listener fed SensorSession, FallEpisode, ImpactTicket, the platform channel and the existing SOS coordinator. The harness checked session identity and eligibility, then observed the real ticket and visibility acknowledgement. It supplied neither a classification nor a sheet command. All replay candidates used the test-only impact source. The existing live-trigger allowlist excludes impact, with Test Mode rechecked before dispatch. Regression tests cover changed mode, stale or invisible requests, duplicates, interruption, cooldown and coordinator arbitration. No separate cooldown or dispatcher was added.

## Vivo replay measurements

Each row is one execution. Registration measures native reconciliation including listener setup, excluding the wait for first hardware data. Processing measures individual listener calls including synchronization and possible ticket handoff. The median is the middle sorted element at index n/2. Lag is maximum observed delay from the mapped schedule.

|Fixture|Calls|Pairs|Reset|Candidates|Registration ms|Mean µs|Median µs|Max µs|Lag ms|
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
|Walking|590|295|0|0|27.915|50.072|43.438|317.188|20.292|
|Shake-like|474|237|0|0|25.483|39.137|35.000|302.291|20.625|
|Spike|312|156|0|0|42.076|37.818|33.750|266.666|19.145|
|Placement|328|164|0|0|28.889|39.952|36.093|222.083|25.991|
|Drop-like bounce|336|168|0|0|40.990|38.461|33.438|594.479|20.389|
|Incomplete|324|162|0|0|45.581|42.957|37.083|430.781|24.416|
|Stale|326|152|1|0|47.437|41.485|35.313|448.021|212.002|
|Overlap|338|169|0|0|51.209|45.214|43.073|394.635|23.700|
|Cancel|160|80|0|1|19.436|56.103|40.521|2263.802|18.828|
|Completion attempt cancelled|268|134|0|1|28.856|52.430|34.375|4386.510|19.460|
|Completion retry|268|134|0|1|53.801|118.029|92.239|3429.219|21.608|

The supported pattern combined seven 0.3 g samples with 7 rad/s rotation, a 3.2 g impact and quiet observation. The longer variant added 55 samples at 1.1 g and 0.55 rad/s before rest. The interrupted stale trace lost 11 scheduled pairs to freshness handling. Every other trace paired all delivered samples. No duplicate candidate or unexpected sheet occurred. The bounce fixture tests only one ambiguous pattern.

|Outcome|Impact to decision ms|Decision to sheet acknowledgement ms|First mapped pair to acknowledgement ms|
|---|---:|---:|---:|
|Cancelled|940|648|2238|
|Cancelled on completion attempt|2020|403|3080|
|Simulation complete|2020|474|3148|

Decision time uses fixture timestamps. Presentation uses callback return to observed visibility, including roughly 40 ms polling granularity. Total uses the monotonic replay origin. These measurements do not establish first rendered frame or audio onset. Both instrumentation runs finished with RESULT_OK. The second ran only the completion fixture. All 11 executions across 10 fixtures met candidate expectations. One intended completion required a retry due to the owner's cancellation.

## Physical observations

The original three-second sheet opened automatically with the Hard Fall Detection label and a visible Cancel SOS control. The owner confirmed the sound and first cancellation. The countdown stopped, history recorded cancellation and fresh monitoring returned. Normal eligibility checks remained in force before subsequent attempts. The retry finished with “Test completed. No SMS sent.” The existing history showed two cancelled fall tests and one completed fall simulation. Negative cases produced no extra history. No history or analytics values were edited.

![Vivo Test Mode countdown](docs/part6d6/test-countdown.png)

After removal of instrumentation and installation of the corrected release, both switches were active for one securely held physical gesture. The owner observed one shake countdown and let it finish. The phone showed successful simulation with no SMS. Recent Alerts showed Test · Shake SOS and Test · Hard Fall Detection SOS. Safety Analytics remained at 2 Alerts Sent and 1 Safe Arrival. Shake-specific cancellation was covered by automated tests only. The shared cancellation control was exercised physically on the fall sheet. Two owner activities were requested, enabling the replay session and listening/cancelling, then one familiar shake. No fall, drop or additional movement exercise was requested.

With both detectors active the phone reported two accelerometer subscriptions and one gyroscope subscription. Fresh paired input enabled the monitoring indicator. No incidental activation was observed. Fall subscriptions paused during the shake workflow and resumed on closing the sheet. Turning Motion off left Fall registered. Turning Fall off released the remaining subscriptions.

|Physical sensor timing from four short system snapshots|Intervals|Mean ms|Median ms|Min–max ms|Derived Hz|
|---|---:|---:|---:|---:|---:|
|Accelerometer|196|19.350585|19.350573|19.350572–19.350625|51.678024|
|Gyroscope|36|19.350535|19.349792|19.349687–19.351459|51.678157|

Nearest timestamp skew across 36 observations averaged 4.865314 ms, median 4.865677 and maximum 4.865730. These are platform measurement timestamps. Physical callback age, startup to first pair, dropped hardware events and queue high-water marks were not measured. The two eight-sample buffers have an estimated 320 bytes of payload excluding overhead. A short whole-app snapshot showed PSS 149,476 kB, RSS 223,820 kB, swap PSS 16,395 kB and CPU rounded to 0%. This cannot isolate detector cost or predict battery drain.

## Guardian correction

The Wrap in [guardian.dart](lib/features/guardian.dart) constrained widths while each panel sized itself vertically. Fitting the longer Background Protection label reduced its content height. Icon dimensions and padding were consistent. Each responsive row now uses IntrinsicHeight and a stretched Row with equal Expanded children. The tallest child sets the row height. The original order, labels, icons, colors, corner radii, typography, 8 logical pixel gaps and interactions remain. Four columns reduce to two or one when required. Background Protection logic was untouched.

|Before on Vivo|After on Vivo|
|---|---|
|![Before](docs/part6d6/guardian-before.png)|![After](docs/part6d6/guardian-after.png)|

At the four sampled centers in the cropped images, the original background spans were y=168–421 and y=168–433 for the other three. The corrected spans were all y=168–485. The 12 pixel mismatch disappeared. The screenshots show normal phone settings. Light and dark widget tests exercised widths 320 and 360 at 1×, 412 at 1.4×, 320 at 1.6× and 280 at 2×, each with Off, Monitoring - Test, Paused, Unavailable and SOS in progress. Row edges and icon alignment passed without overflow. A separate mocked impact test used the real app theme in dark mode at 320 × 640 and 2× text, validating the visible 3, reachable cancellation, history and zero SMS submissions. No device theme or font setting was changed.

## Regression and release

The original 638 checks plus ten Guardian cases passed. Five additional APK exclusion assertions and one new dark countdown test bring the unique total to **654 passed, 0 failed, 0 skipped, 0 interrupted** in the final automated results. Device traces are separate.

|Host coverage|Passed|
|---|---:|
|Full Flutter suite including Guardian matrix|334|
|Additional dark impact cancellation case in 18-test focused rerun|1|
|Native Kotlin|194|
|Tooling|7|
|Internal APK|13|
|Original detector suite|1|
|Sensor synchronization and lifecycle|27|
|Asserted optimized detector replay benchmarks|62|
|Impact tickets|10|
|Release exclusion|5|

Repeated focused runs and 14 exploratory benchmark rows are excluded from totals. Flutter analysis was clean. Existing regressions cover emergency coordination, Motion, Voice, history and analytics. Production changes are confined to the Guardian layout.

The 366.7-second release build produced build/app/outputs/flutter-apk/app-release.apk, 56,393,861 bytes, unchanged in size. Package com.example.guardme, version 0.5.0 (3), non-debuggable, same permissions and local debug signing identity. This is an internal build. The [release verifier](test/device66/verify_release.py) checked the pinned baseline, identical entry inventory, absence of replay markers, identical non-Flutter entries including DEX and absence of a manifest test entry point. Only the three architecture-specific libapp.so files differed.

- Replay target SHA-256 `8aa074bc5dc61249ffce3e2710f59975a44c34242b5eef5f1ee7e4ce493ae4bb`
- Corrected release and installed base APK SHA-256 `20ee3e122527b15922f1748e11f6113d648eaf47cf39b292846bec8ac9c6afb0`

Only the temporary instrumentation package was removed. Its package path was absent on recheck. The compatible in-place install retained application storage. GuardME was never uninstalled or cleared. No changes were made to contacts, MFCC/DTW, noise handling, microphone management, live voice rules, Motion thresholds or existing background implementations. The three encrypted Tulong references and Tulog and Kulong negatives were left in place without reading or re-enrolling them. No unfinished background feature was activated.

## Handoff

Final phone state was Test Mode on, Hard Fall off, Motion restored off, Voice inactive, no active countdown and zero GuardME sensor connections. The final Home check confirmed the simulation history and unchanged counters.

Local checkpoints include f4c0333 for the layout and tests, 60d02da for isolated replay and release checks, and the local report commit containing this document, accessibility regression, screenshots and roadmap. No GitHub push.

For Part 6D.7, first review the live authorization boundary separately. Keep replay permanently excluded from live dispatch. Agree on a consenting recipient, a single authorized alert, cancellation and abort conditions, delivery and duplicate checks, history reconciliation and restoration of Test Mode before any live trial. No live test or Part 6E work has begun.
