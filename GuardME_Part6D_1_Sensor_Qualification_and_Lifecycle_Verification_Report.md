# GuardME Part 6D.1 — Sensor qualification and lifecycle verification

> Historical milestone evidence. Scope and pending actions below refer to that stage. See the [official foreground acceptance and limitations](GuardME_Part6D_Official_Finalization_and_GitHub_Backup_Report.md).

30 December 2026 · Local branch experiment/part-6d1-sensors · Native test scope

**Decision.** The synchronized Kotlin input layer is ready for controlled algorithm evaluation. Keep the current APK. No installation or manual activity is needed for this scope. Physical gyroscope acquisition, paired delivery on the Vivo and real fall recognition remain unverified. Do not enable monitoring or dispatch.

## Evidence and source boundaries

The isolated Part 6D worktree starts at part-6c-foreground-accepted, aaff98fad87923fcb4c4dad283ae7b6f9024c2b9. Reviewed the 6D.0 report and [handoff](docs/part-6d-handoff.md). Compared original source hashes with recovery 7da8f5769017baa172360b370e8ea985cf3a193b before copying. The original checkout, its 50 paths, both recovery archives, tags and published refs remain separate.

| Local checkpoint | Contents |
|---|---|
| d51bc25 | Unchanged recovery HardFallDetector.kt and HardFallDetectorCheck.kt under test/native |
| 8744a67 | test/native/SensorSession.kt, SensorSessionCheck.kt and tool/check_sensors.ps1 |

The report and [roadmap](GuardME_Part6C_Roadmap.md) follow these commits. There is no change to android/, lib/, production packaging or app settings.

## Architecture and Android contract

K is android/app/src/main/kotlin/com/example/guardme/. Recovery K/Guardian.kt uses one SensorEventListener, registers each default sensor at 20,000 µs with zero requested batching, routes gyro separately, then runs shake first on acceleration. A shake resets the fall candidate. It uses callback age of 0–200 ms, converts elapsed timestamp ns to ms, and considers recent callbacks within one second for status. It has no ordered pairing queue. Its fall preference can start a service independently. Accepted K/Guardian.kt:141–188 instead assumes all callbacks are accelerometer events and registration implies Motion activity. Adding gyro directly there would contaminate shake and status.

Android specifies a monotonic per-sensor [event timestamp](https://developer.android.com/reference/android/hardware/SensorEvent#timestamp) using elapsedRealtimeNanos. The [SensorManager registration contract](https://developer.android.com/reference/android/hardware/SensorManager) treats period as a hint. Zero maximum reporting latency requests delivery as available. [Motion sensor units](https://developer.android.com/develop/sensors-and-location/sensors/sensors_motion) distinguish raw acceleration including gravity from angular velocity. Keep 50 Hz requested per stream pending measured joint timing. Higher rates would add callbacks without established benefit.

- Accelerometer input is three signed m/s² axes. Compute the Euclidean norm with double intermediates and divide by 9.80665 m/s² once. Rest is approximately 1 g. Retain gravity. The accepted shake path continues to use its own high-pass calculation in m/s².
- Gyro input is three signed rad/s axes. Spin is their norm. The preserved detector integrates each axis over actual elapsed time and thresholds the vector norm. This approximates rotation, without a complete pose estimate, gravity tilt comparison, rotation vector or extra sensor fusion.
- No threshold changes. Below 0.62 g for at least 80 ms opens a rolling 550 ms window for ≥2.6 g. Rotation ≥0.65 rad and quiet conditions (spin ≤0.35 rad/s, 0.8–1.2 g, magnitude change ≤0.14 g) must support 900 ms of quiet within 2,400 ms after impact. Earlier low intervals can still affect later windows inside an uninterrupted session. That algorithm question remains for 6D.2 + 6D.3.

## What was implemented

Qualification owns a serialized SensorPort with an explicit start and stop. Only the deterministic fake port is connected. An Android adapter is deferred. The fake models two subscriptions sharing one session object. Start checks positive finite reported per-axis ranges, avoids duplicate registration and activates only after both registrations succeed. A false result or registration security exception releases partial subscriptions. Stop invalidates the session before unregistering. Call stop on sensor loss, pause, lock or loss of supported visibility. Explicit restart creates a new callback target. This is a tested lifecycle contract, not a claim of Android Activity integration.

SensorSession copies xyz into two preallocated eight-slot rings. At most 16 vectors and timestamps (320 bytes primitive sample payload, excluding JVM object headers and state) are retained. The arrays are reused. Inputs shorter than three values, nonfinite axes, axis range violations, future events and events older than 200 ms invalidate continuity. Prior-session times, regressing receipt times and duplicate or reversed per-stream events are ignored. Distinct timestamps collapsing to the same detector millisecond, gaps over 120 ms and overflow break continuity. No wall clock, worker, polling or persistent sample log is used.

Processing advances through the lesser of the latest two sensor timestamps. Gyro wins ties. Accelerations preceding the first usable gyro are skipped. Later readings wait for the slower stream and use only preceding or simultaneous gyro information within 120 ms. Both buffered event age and the last gyro receipt-relative age are rechecked at consumption against 200 ms. At a nominal steady rate this can add about one period of waiting. A missing stream cannot generate candidates. A final unmatched tail is discarded on stop. These inherited timing limits remain provisional. Eight slots bound memory even if delivery rates diverge.

On interruption the queues, timing, spin and magnitude are invalidated and the detector is replaced because its own reset retains gyro time, spin and previous magnitude. The new receipt boundary excludes earlier samples. No timer claims loss during complete silence. Inactivity is handled on the next input or explicit stop. Counters describe the session only. Candidates are counted in memory with no UI, service, SOS, SMS, history or analytics output.

## Physical evidence and limitations

The 6D.0 inventory already confirmed STMicro lsm6dsm non-wakeup accelerometer and calibrated type-4 gyro on Vivo V2061. No repeated enumeration, new phone session, raw trace collection or device modification was needed.

| Measurement | Accelerometer | Gyroscope |
|---|---|---|
| Advertised frequency | 1–415.97 Hz | 5–415.97 Hz |
| Requested in recovery and fake contract | 20 ms, latency 0 | 20 ms, latency 0 |
| Reported range and resolution | 78.4532 and 0.0023928226 m/s² | Unknown |
| Actual capture | Prior Motion session, 4,833 samples over 93.535 s, 51.6809 Hz | No qualified capture |
| Mean / maximum interval | 19.349505 / 19.349740 ms | Unknown |
| Median / distribution | Unavailable from summary | Unknown |
| Delivery | Last sample 22.477 ms late, no invalid timestamps or gaps above 250 ms in that session | Unknown |

Source is the original GuardME_Part4A_Report.md lines 18–20, 41, 64 and 74. Another session reached 206.905 ms delay before minimizing, enough to exceed the experimental age gate. A recorded movement interval ranged 9.05–10.77 m/s². There is no paired trace establishing synchronization, batching, precision under motion, losses or gyro drift. At the measured mean interval four intervals span only 77.4 ms, so an 80 ms condition can require six observations. Use actual timestamps for fixtures. Do not extrapolate timing or power to screen-off operation.

## Automated verification

| Final run | Passed | Failed | Skipped | Interrupted |
|---|---:|---:|---:|---:|
| Flutter, single worker | 307 | 0 | 0 | 0 |
| Existing Kotlin | 194 | 0 | 0 | 0 |
| Benchmark tooling | 7 | 0 | 0 | 0 |
| Accepted internal release APK checks | 13 | 0 | 0 | 0 |
| Preserved detector main suite | 1 | 0 | 0 | 0 |
| New named sensor scenarios | 27 | 0 | 0 | 0 |
| **Total** | **549** | **0** | **0** | **0** |

Counts use the accepted convention, including nine base native suites and 47 streaming, 48 bilingual, 45 enrollment, 23 monitoring and 22 exclusion checks. Static analysis found no issues. The benchmark is separate from the 27 scenarios. Device activities and new release compilation are outside these totals. During setup an early tooling invocation stopped at the missing BatchKt helper. A subsequent seven-test attempt had two errors because JAVA_HOME was unset and the helper could not compile. Setting the process JDK to 21 and building the helper resolved both. All final suites completed.

From the worktree root use flutter pub get --offline, flutter analyze --no-pub, flutter test --no-pub --concurrency=1 --reporter expanded, tool/kws/compile.ps1, python tool/kws/test_bench.py, tool/kws/check_stream.ps1 and tool/check_sensors.ps1. Use JDK 21 and the cached Kotlin 2.2.20 dependencies. The unchanged reference check was run separately by the sensor script. The new scenarios include stationary and irregular ordinary motion, three-axis vector copying, low g, impact, rotation, one full candidate, asynchronous jitter, different rates, both missing streams, stale buffered gyro, receipt boundaries, duplicates, reversals, invalid values, gap handling, hardware absence, denied/partial registration, repeated calls, stale callbacks, sensor loss, restart and simultaneous shake fanout.

Ran tool/check_release.py with Android build-tools 36.0.0 and the existing private configuration against the archived Part 6C APK. SHA-256 bc3249d12e882d7c015ca7e9d92a2c34a7bccc88d917aca0c3a1c29d31561cb2 matches the acceptance log. No rebuild was warranted because every change is outside the shipped app. Public signing and example package identity remain release blockers. No installation, uninstall, enrollment access, push or emergency action.

## Resource measurements

Laptop JVM, synthetic stationary loop, 20,000 warm-up events followed by 200,000 timed events. Fake startup 59 µs. Mean 90.778 ns/event, maximum 89.1 µs, thread CPU 31.25 ms and measured thread allocations 424 bytes over the timed loop. All 110,000 pairs including warm-up were consumed with zero continuity breaks. Synthetic cadence is exactly 20 ms per stream in this loop, unrelated to laptop execution speed. The asynchronous fixture deliberately leaves one trailing sample pending. Timing includes instrumentation, JIT and scheduler effects. Allocations exclude setup, registration and interruption resets. No Android CPU, heap, listener count, startup, actual drops or long-duration battery result is implied. Future measurement should compare matched idle, Motion, paired sensors and combined voice sessions.

## Compatibility and handoff

- The real accepted ShakeDetector still produced one 560 ms gesture while the test subscriber stopped and restarted. For later integration, share raw acceleration through independent consumers, route gyro separately, preserve Motion-only service ownership and never unregister another subscriber. Keep shake priority and one shared SOS reservation. Android co-registration is unverified.
- MFCC + DTW, three encrypted positive templates and two exclusions, microphone state, Guardian notifications, UI styling, dark mode, accessibility, manual SOS, tile, widget, countdown, cancellation, cooldown, contacts, location, Safe Arrivals and history remain on the unchanged accepted path. Regression evidence is automated. No new device acceptance is claimed.
- Preserve the original switch and AI Guardian Status in recovery. In 6D.4 + 6D.5 address R ShakeAlert.detect requiring armed and automatic consent while lib/main.dart excludes Test Mode from armed. Require an independent simulation-only path through the established coordinator before enabling any live source. No such authorization change here.
- Keep service restarts, wake leases, microphone, locked-screen monitoring, boot warnings, notifications and battery experiments in 6E. Later require invalidation on service loss and fresh paired input after resume. Do not replay delayed batches into emergency logic.
- **Next, only after approval** — 6D.2 + 6D.3 should compare the unchanged detector against boundary fixtures for overlapping low windows, sparse observations, single spikes, turn cancellation, residual motion, drops and hard shakes. Vary cadence and delivery order independently. Track lost positives and admitted negatives before tuning. Use a short separately approved foreground harness only when real joint timing is needed. Collect aggregate rate, median, jitter, skew, range, clipping and cleanup during rest, slow rotation and gentle handling. No falls, drops or live alerts. Human-fall reliability remains unknown.
