# GuardME Part 4A acceptance record

18 December 2026 · Physical Android device · Closed with limitations

**Part 4A closed with limitations.** The owner authorized supervised Part 4B production implementation and physical trials on 19 December 2026. Historical Part 4A statements below describe the earlier build. The separate Part 4B report tracks the shake detector, cancellation, native SMS and bounded wake-lock work. A5 remains failed. A6 remains partial. A7–A10 are not accepted.

## Readiness — partially passed

The clean main checkout at 6bfc1f1 ended at Part 3. Home had fixed Inactive and Off labels, Settings contained disabled switches, and the only app service was LocationRefreshService. The installed app also lacked a Guardian service. Acquisition was implemented here with the user's approval before physical testing.

- One process-wide native accelerometer listener serves the visible Activity and an independent non-sticky foreground service. Both preferences default off and are stored in private Android preferences. The notification stop action disables motion and retains the background preference.
- Home requires a callback within the last second for Monitoring. It reports the service separately. Voice detection remains unavailable. Reopening with both preferences enabled requests service startup from the visible app. No receiver restarts a force-stopped app.
- Debug diagnostics use a 600-entry memory ring with lifecycle markers and roughly five-second windows. Process death loses history. Capture before force-stop. Compare elapsed realtime with uptime for an estimate of suspend time. Screen state alone cannot prove suspend.
- Sensor timestamps and callback receipt use the elapsed realtime nanosecond clock. Frequency is (samples − 1) divided by the first-to-last sensor duration. Gaps above 250 ms in samples and callbacks are counted separately. Check window boundaries, maximum delivery delay and magnitude range against movement times. A notification alone cannot establish continuity.

## Device

USB-connected vivo V2061, Android 12 (API 31). STMicro lsm6dsm Accelerometer Non-wakeup. Android reports 1.00–415.97 Hz and FIFO maximum/reserved 10,000/1,000 events. Requested 20,000 µs (50 Hz), zero requested batching latency. Battery saver and stay-awake while plugged in were both off. Standby bucket 10, background app-op default allow, no GuardME device-idle whitelist match. Vendor battery restrictions unverified.

**Device preparation — passed.** Debug APK built and installed in place with adb install -r. Cold launch succeeded. Native diagnostics confirmed 78.4532 m/s² maximum range, 0.0023928226 m/s² resolution and no wake-up accelerometer. Before enabling motion, both preferences were false, the service and listener were inactive, and the count was 0. This is an initial idle observation only.

## Physical profiles

| Profile | Result | Evidence still needed |
| --- | --- | --- |
| A1 foreground | Passed | Continuous sensor timestamps and clear movement response. One early callback pause, detailed below. |
| A2 preferences and Home | Passed | All four configurations, listener counts, Home, Settings and reopening verified on the vivo. |
| A3 background | Passed | Home 62.29 s, Calculator 138.96 s and separate user-confirmed movement. |
| A4 locked | Passed | Three separate USB-connected runs exceeded 30, 60 and 180 s. No substantial suspend observed. |
| A5 unplugged | Failed | Delayed batches, then vendor terminations on all 5/10/15-minute trials including a separate 5-minute Unrestricted comparison. |
| A6 offline | Partially passed | Visible and minimized acquisition passed. User reported a locked-screen failure. The interrupted run lost the timing evidence. Offline storage checks remain open. |
| A7 recents | Not tested | No controlled run on the original 4A build. On 21 December the supervised 4B release survived a USB-connected Recents swipe. Service samples rose from 14,208 to 14,577, then 15,122 after reopening. See the B7 interruption finding in GuardME_Part4B_Report.md. |
| A8 stop | Not tested | Both switches, notification action and location independence |
| A9 force-stop | Not tested | Termination, absence of restart and manual recovery |
| A10 battery | Not tested | Matched off/on observations, preferably 30 min each |

### A1 evidence

User confirmed increasing samples with service off, performed the requested stationary and movement sequence, and reported the display stayed on, readings changed and no SOS occurred. No SMS was requested or observed. Android sensorservice showed one GuardME listener with 20,000 µs period and 0 µs batching. One registration marker and no unregistration through capture.

- Session 127085454988488, registration wall time 1797599136618 ms since epoch. At 93.535 s, 4,833 samples, **51.6809 Hz**. Mean and maximum event intervals 19.349505 and 19.349740 ms. Zero invalid timestamps and zero sample gaps above 250 ms. Last sample 127178955033713 ns, received 127178977510692 ns, delay 22.477 ms.
- Six quiet windows from 25.046 to 55.115 s contained 1,554 readings averaging 9.7503 m/s². Subsequent movement windows ranged from 8.1234 to 12.3150 m/s². Window alignment is approximate. The summary cannot identify individual tilt directions.
- One 255.364 ms inter-callback pause during session seconds 5–10. Worst sample delivery delay 258.774 ms in that window. No corresponding sensor timestamp gap. All later windows through capture had maximum delay under 79 ms. Cause unknown. Compare subsequent runs before relying on delivery latency.

A non-wake-up sensor warrants testing for delayed delivery. No locked-screen failure has been established.

### A2 and A8 observations

On the restored UI build, Settings order below is Motion Detection / Background Protection. The disabled voice control and Home's Unavailable voice status remained consistent.

| Preferences | Home and native evidence |
| --- | --- |
| Off / Off | Inactive, both cards Off. Zero listeners and services. Stopped count 684 unchanged across 50.62 seconds. |
| On / Off | Monitoring, motion On, background Off. One listener, zero services. 461 samples at 51.6808 Hz. Home key unregistered at 525, zero listeners while hidden. Returning started a new session with 294 samples at 51.6807 Hz and one listener. |
| On / On | Both cards On, Monitoring. Both persisted values true. Session 128664266713250 continued through service start at sample 2,792. At 3,247 samples, 51.6804 Hz, zero gaps or stalls, one listener, one foreground service, notification 4104 with one action. |
| Off / On | Settings showed Waiting for motion. Inactive, both runtime cards Off. Service stopped at 5,169 samples, count unchanged after minimizing. Zero listeners, services or matching notification. Android preferences contained false / true. After an idle process kill and manual launch, session and count reset to zero, preferences restored, Home remained Inactive. This was not a force-stop test. |

[Android suspend mode documentation](https://source.android.com/docs/core/interaction/sensors/suspend-mode) explains why the non-wake-up sensor may buffer readings until resume and discard older samples on overflow. At 51.68 Hz, 10,000 samples cover about 193.5 seconds at maximum capacity, while 1,000 reserved samples cover 19.35 seconds. These are capacity estimates, not measured standby behavior.

On the initial build, Home showed Inactive and both switches were off. Motion disabled unregistered the listener at elapsed time 127213261432189 ns. Count remained 6,704 at 127481192736670 and 127772587218434 ns. The latter was 559.326 seconds after unregistering. No active Guardian service or listener. This does not cover stopping a running foreground service.

### A3 background

**Home key — passed.** Session 128833252047717 started at elapsed time 128833252047717 ns, service at 128833272452352 ns. Initial snapshot 458 events. At hide 527, before return 3,746, after return 4,060. In the 62.288 s hidden interval 3,219 callbacks arrived at 51.6801 Hz versus 51.6809 Hz in A1. Maximum sample interval 19.351 ms, callback interval 35.631 ms and delivery delay 29.270 ms. First and last event → receipt pairs in elapsed ns were 128843464115858 → 128843477324900 and 128905731820627 → 128905746384512. No gaps, stalls or invalid timestamps. One listener, one foreground service and notification 4104. Home returned to Monitoring with both runtime cards On. The session maximum delay of 206.905 ms occurred before minimizing.

**Other app — passed.** The user reported Calculator and movement around one minute. The first capture covered only 102.707 s, 5,307 callbacks, 51.6804 Hz, maximum delay 30.247 ms. Magnitudes ranged from 7.341 to 13.625 m/s², with variation in windows beginning around seconds 60 and 65. Repeated for duration after the user confirmed Calculator was open. No other app content was inspected.

The repeat covered 138.963 s hidden, from 12,221 to 19,403 samples. 7,182 callbacks at 51.6807 Hz, maximum interval 19.352 ms, callback pause 31.878 ms and delay 31.750 ms. Event → receipt pairs in ns were 129069739907172 → 129069753616689 through 129208689388012 → 129208702868147. No missing intervals, invalid timestamps, service changes or listener duplication. Same session at 19,771 events after return. Both cards On, Home Monitoring.

### A4 short USB-connected screen-off intervals

The phone remained connected to USB. Recorded periods are SCREEN_OFF to SCREEN_ON, not time to credential entry. Session 128833252047717 continued from A3. These results cannot establish unplugged suspend behavior.

**30 s minimum — passed.** Actual 104.149 s, count 22,040 → 27,423. 5,383 callbacks, 51.6809 Hz. Maximum sample interval 19.351 ms, receipt gap 58.584 ms and delay 52.998 ms. First and last event → receipt in ns 129259733174187 → 129259745624533 and 129363872149181 → 129363884906525. Motion in the 15–20 s window ranged 9.05–10.77 m/s². A separate 61.87 m/s² peak occurred around 95–100 s, cause unknown. No late burst, invalid timestamps or service interruption observed. No evidence of substantial processor suspend.

**60 s minimum — passed for callback continuity.** Actual 132.780 s, count 29,034 → 35,896. 6,862 callbacks at 51.6803 Hz. Maximum sample interval 19.352 ms, receipt gap 59.043 ms and delay 65.393 ms. First and last event → receipt in ns 129395063983764 → 129395077514325 and 129527822405890 → 129527838460681. No post-wake batch, service loss or measurable suspend. The user reported tilting around 30 s. The largest magnitude changes occurred 65–85 s after screen-off (7.37–13.14 m/s²). Exact tilt timing is unverified because only magnitude summaries are retained.

**180 s minimum — passed.** Actual 194.265 s, count 37,574 → 47,613. 10,039 callbacks at 51.6801 Hz. Maximum sample interval 19.351 ms, receipt gap 75.377 ms and delay 69.193 ms. First and last event → receipt in ns 129560310856619 → 129560323465929 and 129754544113824 → 129754558161480. Movement at 105–125 s, range 7.21–12.50 m/s². One service and one listener throughout observed checkpoints. No session gaps, stalls, invalid timestamps, post-wake batch or measurable suspend. Elapsed minus uptime differences around ±1 ms per window are clock rounding noise.

### A5 unplugged standby and investigation

**Initial run — failed real-time delivery.** User reported a 5-minute run. Recorded power disconnect preceded screen-off by 4.481 s. Screen-off actually lasted 205.496 s, then power returned after 2.612 s, before USER_PRESENT. This run does not fulfill the five-minute duration. No ADB polling during standby.

Session 128833252047717, 50,133 → 60,753 samples. 10,620 samples at 51.6817 Hz, 19.451 ms maximum sample interval, no timestamp gaps or invalid samples. The session accumulated 34 callback stalls above 250 ms. Maximum callback gap 15,614.922 ms and delivery delay 15,610.781 ms. Estimated sleep 130.812 s from elapsed time minus uptime with per-window rounding. Magnitudes 7.61–13.80 m/s² near the midpoint. One batch contained 813 samples spanning 15.712 s of sensor time, processed in 126.2 ms. The first sample in that batch was measured at 129816135069531 ns and received at 129831745850408 ns. Delivery resumed periodically before unlock. Sample continuity did not mean prompt processing.

After return, Home correctly showed Monitoring and “Sensor delay detected this session”. One active sensor, one Guardian service and notification 4104, no listener restart. Sensorservice confirmed 20,000 µs period, zero requested batching, non-wake-up, FIFO 10,000/1,000 and WakeLockRefCount 0. Battery saver and plugged stay-awake off, standby bucket 10, no matching GuardME power lock. Geolocator plugin service present, dedicated LocationRefreshService absent. No evidence of a manufacturer kill. Vivo-specific settings remain unverified.

**Recommendation** — keep Part 4B on hold. The timing matches processor suspend with buffered delivery. A faster listener or service restart would not wake a suspended processor. Prefer a wake-up accelerometer where available, validate latency on each supported device, and expose limitations on unsupported phones. On this vivo, evaluate only with approval a time-limited user-started partial wake lock during an explicit monitoring session, with immediate release on stop or error and matched battery measurements. This would increase power use and cannot guarantee survival under all Android power restrictions. No power-management changes made.

**5-minute repeat — failed.** Android battery history recorded 403.285 s screen-off, from +8h45m53s733ms to +8h52m37s018ms, with power returning within 72 ms of screen-on. The user reported movement at the cue. No ADB polling. Android ApplicationExitInfo for the previous GuardME process at 22:02:03.881 explicitly recorded “stop com.example.guardme due to stop by com.vivo.abe” (reason 10, unknown subreason, importance 125). The generic reason label does not establish a user action. No crash established. The original in-memory history was lost. Reopening began session 130577715962378 with a fresh registration and a service start 1.77 s later. At 1,008 new samples the worst delay was 1.466 s. These samples do not count as standby data. Home showed Monitoring and a delay notice, but did not disclose loss of the preceding session.

A second limitation is now confirmed in addition to suspend. A wake lock cannot be relied on to prevent vendor process termination. Evaluate an unclean-session marker with coarse lifecycle checkpoints and a visible prior-interruption warning, without persisting raw motion. Check the phone's app-specific background policy before proposing any user-approved comparative trial. [Android wake lock guidance](https://developer.android.com/develop/background-work/background-tasks/awake/wakelock) warns of substantial battery impact.

**10-minute run — failed.** Android battery history showed plug=none at +8h54m13s052ms, screen off +8h54m15s554ms, on +9h04m36s695ms (621.141 s), plug=usb +9h04m45s417ms. User reported movement and GuardME absent. Android exit at 22:09:38.395 again explicitly named com.vivo.abe. Before relaunch both preferences were true, zero listeners and zero Guardian services, no matching notification. User movement and callback latency cannot be reconstructed after process death. Battery 89% on reconnection. Manual reopening began session 131365679875484, one listener and service, 405 new samples at 51.6837 Hz with a 1.336 s maximum startup delay.

**Read-only battery policy check.** GuardME → App info → Battery showed Optimized checked, Unrestricted and Restricted unchecked. RUN_IN_BACKGROUND and RUN_ANY_IN_BACKGROUND were both default allow. No device-idle allowlist entry. No setting changed. The observed exit identifies Vivo's stopping component, not the specific policy responsible. Android's visible setting may not control all vendor policies.

**15-minute Optimized baseline — failed.** Screen off +9h11m26s812ms to +9h26m55s663ms (928.851 s), entirely between plug=none +9h11m22s260ms and plug=usb +9h27m01s474ms. User confirmed movement and GuardME absent. Starting session 131365679875484 had 16,310 samples at the pre-test check. Exit 22:25:48.343 was attributed to com.vivo.abe again. On reconnection 90% battery, both preferences true, zero listeners and Guardian services, notification absent, no surviving session timing. No ADB polling. Optional 30-minute standalone run deferred given repeated termination.

**Approved Unrestricted comparison — failed.** Confirmed Unrestricted selected and GuardME in the device-idle allowlist. Start session 132731759751707, 408 samples, one listener and service. Unplugged +9h29m05s120ms, screen off +9h29m10s229ms to +9h34m32s508ms (322.279 s), reconnected +9h34m41s496ms. User confirmed movement. Exit 22:43:02.415 again explicitly attributed to com.vivo.abe. Still allowlisted, preferences both true, zero listeners or Guardian services and notification absent. Post-check battery 90%. No standby data survived. Restored Optimized, confirmed the selection and absence of the device-idle entry. Do not recommend an Android Unrestricted exemption as a fix on this device.

### A6 offline and interruption follow-up

On 18 December Android reported Wi-Fi, mobile data and airplane mode off and no active default network. Session 133152478915539 advanced from 2,347 to 2,789 samples in the foreground. After minimizing for approximately 25 seconds the count was 4,131 at 51.6820 Hz, then 4,468 on return. One listener and service remained active with no additional stalls or sample gaps during these checks.

**Locked offline — failed by user observation.** The conversation was interrupted before the planned post-unlock capture. The retained Android exit descriptions at 22:52:23 and 23:00:09 on 18 December were “remove task”. They cannot establish why the locked test failed or whether network state contributed. No lock duration or latency can be verified. These records do not constitute a controlled A7 run.

On 19 December the follow-up check found Wi-Fi back on, mobile data and airplane mode off, both Guardian preferences off, zero Guardian services and zero listeners. No settings were changed on resumption. A7–A10 and the remaining physical regressions are paused. The short foreground and screen-on results support evaluating a foreground-only shake prototype if approved. Automatic detection and live sensor-triggered SMS remain disabled. Background and locked-screen emergency protection are not validated.

### Interface and confirmation requirements

**Passed** — inspected Home, Location Privacy, Safety Features and Notifications & Alerts directly on the vivo. Corrected a split word in the Background Protection card and verified all three labels and icons after a second in-place update. Refresh and Delete fit side by side. The reopened app showed Inactive, background off, motion off, voice unavailable, Test Mode and two selected contacts. Location saving remained on with five-minute retention and automatic refresh off. This visual check does not verify every switch combination.

Home follows the Stitch three-icon layout. Monitoring means recent samples only. The Background Protection icon follows actual service state. Location Privacy uses the same icon rows as Safety Features and Notifications & Alerts. Use `--dart-define=GUARDME_DIAGNOSTICS=true` for the optional debug location and SMS checks. Native timing summaries remain available independently.

Every future shake, voice and hard fall or impact event must present a visible, cancellable three-second SOS modal before any authorized send. Part 4A includes simulation-only sheet variants. No detector invokes the modal. Non-manual live submissions are blocked in the coordinator and Android SMS dispatcher bridge. Background and locked-screen confirmation are untested and must not silently send if the user cannot see or cancel the countdown.

## Regression

**Passed** — final layout build installed and opened on the physical phone. Analysis found no issues. All 105 tests passed again in 77 seconds.

**Passed** — after the interface update, Flutter analysis found no issues and 105 tests passed in 99 seconds. Six additional tests cover the three simulated modal countdowns and cancellation, and blocking all three non-manual triggers with live authorization. No live SMS was requested.

**Passed** — all 99 Flutter tests passed in 75 seconds before the interface update. These tests cover application logic and simulated UI state. They cannot establish physical sensor continuity.

Updated Flutter analysis **passed** with no issues. Android debug build **passed** after correcting the nullable file descriptor in the Activity diagnostic override. The new Home status widget test initially failed because the test did not simulate a resumed app. It passed individually with an explicit resume event.

Before changes, 98 Flutter tests passed and analysis found no issues. No Android unit test source set was present. Physical regression is not tested. Retain Part 3 live SMS evidence without sending another message. Still verify contacts, selection, manual countdown and cancellation in simulation, SMS configuration, encrypted storage, fresh and cached fixes, adaptive refresh and navigation.
