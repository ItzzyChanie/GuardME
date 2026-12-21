# GuardME Part 4B — supervised Shake-to-SOS

19–21 December 2026. Supervised physical trials complete. Production acceptance withheld because locked standby failed. No Part 4C work.

## Test protocol

The release build uses the production message, existing Android SMS dispatcher and encrypted settings. Production authorization is distinct from prior debug test authorization. Supervised acceptance requires exactly two selected eligible recipients. Test Mode stays user controlled. No sensor playback or injected alerts count as physical evidence. The release build uses the project's existing local signing configuration for an in-place update.

A live foreground shake requires five alternating acceleration peaks along a common axis within 1.15 seconds. Initial Medium threshold is 16 m/s² after gravity filtering. Low uses 22 and High uses 12. The minimum reversal spacing is 65 ms, maximum 350 ms. Events delivered more than 150 ms late are excluded. These are starting values, not calibrated accuracy claims.

Background detection issues an alert with Cancel SOS and Review SOS. Review brings up the shared visible countdown. A missed or dismissed notification cannot authorize SMS. The review ticket expires after 30 seconds. Android restricts [background activity launches](https://developer.android.com/guide/components/activities/secure-bal). The trial does not rely on a hidden three-second timer. A partial wake lock on a non-wake-up accelerometer is bounded to ten minutes per active service session. The [battery cost](https://developer.android.com/develop/background-work/background-tasks/awake/wakelock) and vendor process termination remain open risks.

## Implementation checks

**Passed.** All 105 Flutter tests passed, Flutter analysis found no issues, and 11 standalone Kotlin detector checks passed with the installed Kotlin compiler. The supervised release build compiled and installed over the existing app using adb install -r. The initial snapshot showed two selected contacts, Medium, motion and background off, zero listeners, no Guardian service, no held Guardian wake lock, zero gestures and zero submissions. No physical acceptance result is inferred from these checks.

### First supervised gesture

The user confirmed both selected recipients were their test devices, enabled release SMS authorization and turned Test Mode off. GuardME showed two selected contacts and native policy enabled. The user deliberately allowed the first countdown to complete, so this is the B2 transmission, not B1 cancellation evidence.

One Medium gesture recognized in 696 ms with 25 ms final-sample latency. Detection at elapsed 178685290 ms, modal countdown start 178685574 ms (native presentation estimate 289 ms), countdown 3,001 ms, then two native handoffs 178688740 and 178688826 ms. Delivered state 178700944 ms. Exactly one gesture, two submission attempts and zero cancellations. No retry. After closing the sheet motion, service, listener and wake lock were off.

**Manual cancellation — passed.** After B1 the owner pressed manual SOS and cancelled with production authorization enabled. Neither receiver got a new SMS. The native submission counter remained at two. No manual transmission was requested.

The user confirmed no B4 reception. Reopening after the Vivo stop created a new process with reset counters. Motion initially resumed from persisted consent and was turned off by the tester before B5. The two submissions reported after B5 are additional to the four confirmed before B4.

## Physical acceptance

| Profile | Status | Observations |
| --- | --- | --- |
| B1 foreground cancellation | Passed | Second physical shake, 503 ms gesture, 14 ms final-sample delay, 271 ms to countdown. Cancelled 1,007 ms after countdown state. Submissions stayed at two from B2. Both receivers confirmed no additional SMS. Motion disarmed and Android listener count was zero. |
| B2 foreground transmission | Passed | Owner verified exactly one production SMS on each authorized phone, with labeled latitude and longitude. No duplicate on either phone. Fresh versus cached source not independently recorded. |
| B3 outside GuardME | Passed | Calculator visible. Cancellation gesture 522 ms, sample delay 13 ms, notification posted after 27 ms, cancelled at +2.864 s. No additional handoff. Next gesture 503 ms, sample delay 14 ms, notification after 31 ms, countdown after Review at +20.044 s. Countdown 3,001 ms. Delivered state and exactly one new SMS confirmed on each phone, zero duplicates. Four cumulative submissions. Motion, service and wake lock off after sheet closure. |
| B4 unplugged locked | Failed | Vivo unplugged and dark 322.533 s. User reported no alert and GuardME absent after the physical shake. Android exit 19 December 11:39:35.370 explicitly named com.vivo.abe. Zero services and listeners on return. No accessible cancellation opportunity. Locked live transmission withheld. The bounded wake lock cannot prevent vendor process termination. |
| B5 offline | Passed | Foreground with no data network, airplane mode off before and after. Gesture 541 ms, final sample delay 15 ms, modal 280 ms, countdown 3,000 ms. Two native submissions 95 ms apart, delivered state. Owner confirmed exactly one SMS with coordinates on each phone. No duplicates. Fix source unverified. No unavailable fallback trial needed. |
| B6 ordinary handling | Passed | User reported normal pickups, set-downs, rotation and walking without an alert or SMS. Medium sensitivity. 9,731 samples at 51.6794 Hz (~188.28 s), zero gaps or stalls. USB disconnected 190.441 s. No evidence requiring recalibration in this short run. No daily-rate estimate. |
| B7 settings | Passed | Disabling Automatic Emergency SMS blocked shake activation. The three sensitivity selections reached the native detector. Both stop paths released their resources. See the separate interruption finding below. |

## B7 follow-up on 21 December

- On 19 December the owner reported a deliberate shake with Automatic Emergency SMS off, High selected, and both monitoring switches on. No alert or new message. Native arming was false and the post-B4 counters stayed at one gesture and two submissions from B5. Android still granted SEND_SMS. The app's consent setting prevented dispatch independently of that grant.
- On 21 December High was still selected. With both switches on, Android reported one active accelerometer connection, one foreground service, notification 4104 and one GuardME partial wake lock. Use the app UID to count sensor connections because the release class name was shortened to N.g.
- Turning Background Protection off left the foreground listener running at sample 8,721 and released the service, notification and wake lock. Low then Medium were reflected natively at counts 10,052 and 10,347. Re-enabling background monitoring restored exactly one of each resource at 10,624. The switch-to-threshold mapping was checked. Physical detection thresholds were not individually calibrated for Low and High.
- With Background Protection still selected, switching motion off stopped the count at 16,648. The count stayed unchanged after disabling background and returning Home. Zero listeners, services, notifications and wake locks. Home showed Inactive. Motion Detection, Background Protection and Automatic Emergency SMS were off. Sensitivity was Medium. Test Mode was left under user control. No new live send during this follow-up.

### Reported disappearance — unresolved

Android recorded a GuardME process exit at 11:53:37.592 on 19 December with reason 10 and description “remove task”. It did not identify who initiated removal. This is distinct from the B4 exit naming com.vivo.abe. The supervised build can also turn motion off after ten minutes or upon completion of a trial. Neither mechanism can be assigned as the cause of the reported symptom from the available evidence.

During the controlled USB-connected Recents swipe on 21 December, the notification remained visible. While the Activity was absent, two service snapshots showed 14,208 and 14,577 samples at 51.67 Hz, zero sample gaps and zero callback stalls. Reopening showed Monitoring with both cards On, 15,122 samples, and one listener. No new exit record. This single successful run does not guarantee survival in standby.

## Option A follow-up — 21 December 2026

**Partially passed.** In Settings → Battery → Background power consumption management, GuardME was set to Smart control. With the owner's approval, only GuardME was temporarily changed to “Don't restrict background power usage”. This is a Vivo control in com.vivo.abe. GuardME remained absent from the Android device-idle allowlist. Settings → Apps → Special app access → Autostart showed Allowed for GuardME. Autostart was not changed. No Recents lock was applied.

Automatic SMS remained disabled. The starting snapshot showed Medium, one listener, one foreground service, one partial wake lock and notification 4104. Sample count 471 at 51.6715 Hz, no gaps or stalls. The owner disconnected USB and confirmed that the display stayed dark. No ADB polling occurred until reconnection.

- Screen off +2.670 s to +320.678 s in battery history, a total of 318.008 s. USB reconnected at +328.584 s. The notification remained visible, and the service had been running for roughly 403 s. The pre-existing exit record was unchanged. Post-return count 20,021 at 49.8213 Hz, rising to 20,114. These are session snapshots, not screen-off-only counts.
- **Continuous processing failed.** Two sample gaps and 11 callback pauses over 250 ms accumulated between snapshots. Power history recorded a 34.060 s processor non-running interval from +283.405 s to +317.465 s. That duration is not a measured callback delay. The release build lacks per-window timing summaries. No shake, cancellation or live SMS was attempted. B4 remains failed.
- The app reported its wake lock held after return, but Android's active lock list did not show it. Battery statistics reported 193.492 s actual wake-lock time. The discrepancy warrants investigation. Battery readings were 100% and 98% around the test, insufficient for attributing consumption to GuardME.
- Restored and verified Smart control. Motion Detection, Background Protection and Automatic Emergency SMS off. Final count 22,539, zero listeners, services, wake locks or monitoring notifications. No submissions. One successful service-survival trial is insufficient to recommend a permanent battery exception.

## Combined battery policy and wake-lock check — 21 December 2026

**Service survival passed. Real-time processing failed.** With approval, GuardME alone was set to Android Unrestricted and Vivo Don't restrict background power usage. Android's device-idle allowlist included GuardME before unplugging and on return. Autostart was unchanged. Automatic SMS stayed disabled. The owner left the phone still with the display off. No USB polling, shake or live send occurred during the trial.

The supervised release now retains bounded screen-off summaries, including sample and receipt gaps, delayed samples, elapsed time minus uptime and the app's local lock flag. The instrumentation uses existing callbacks without extra timers, lock renewals or raw sample storage. The lock timeout stayed at ten minutes. The updated APK installed in place. Flutter analysis was clean, all 105 Flutter tests passed, and standalone JVM checks passed for the detector (11 cases) and timing (delayed batch, silent interval and sensor gap).

| Measurement | Result |
| --- | --- |
| Session | 353145644238868, continuous through return |
| Screen-off interval | 317.974 s, elapsed ns 353169350877140 to 353487325027798 |
| Count at screen off → on | 1,224 → 17,552, 16,328 callbacks |
| Estimated processor sleep | 63.356 s total, 30.867 s maximum between internal callbacks |
| Callback stalls above 250 ms | 4, all with app-side lock flag true |
| Maximum callback pause / event delivery delay | 31.122 s / 31.116 s |
| Samples older than the detector's 150 ms limit | 3,206 of 16,328 (19.6%) |
| Sensor gaps above 250 ms | 1, maximum 2.032 s |
| Battery readings before and after | 100% each, insufficient to measure energy cost |

The app recorded lock acquisition at elapsed 353145671259233 ns and explicit release at 353544591948610 ns, about 399 s later. Its flag stayed true at both screen transitions. After reconnecting Android did not list an active GuardME lock. Battery accounting reported 252.333 s actual lock time during 325.950 s on battery. Android also recorded a processor non-running interval from +4m37.563s to +5m08.878s. These observations establish delayed callbacks before the ten-minute limit. They do not identify which policy affected the lock. [Android's wake-lock state listener](https://developer.android.com/reference/android/os/PowerManager.WakeLock#setStateListener(java.util.concurrent.Executor,%20android.os.PowerManager.WakeLockStateListener)) requires API 33, above the phone's API 31.

Restored Vivo Smart control. Android already showed Optimized on return to its Battery page, confirmed a second time with no GuardME exemption. Final count 20,511 stayed fixed. No listener, service, wake lock, notification or SMS submission remained. Medium sensitivity, both monitoring switches off. Do not recommend permanent exemptions or blind wake-lock renewal. Treat locked shake detection as unreliable on this device. The previous trial used session-wide counters, so differences between the two runs cannot establish an improvement.

## Decision

Three authorized sends (B2, B3 and B5) produced six native handoffs and six independently confirmed receptions across two devices. Zero reported duplicates. The two shake cancellations and manual cancellation produced no additional messages. No false alarm was observed during B6's limited exposure. B4 remains failed. Do not rely on locked or unattended monitoring on this vivo. Preserve the visible cancellation requirement. Before another locked live trial, verify service survival and a usable cancellation action after unplugged standby. Review the supervised disarm behavior and prior-session interruption reporting before deployment.
