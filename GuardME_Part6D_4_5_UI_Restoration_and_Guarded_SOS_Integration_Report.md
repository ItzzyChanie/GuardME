# GuardME Part 6D.4 + 6D.5 — Original UI and guarded SOS integration

> Historical milestone evidence. Scope and pending actions below refer to that stage. See the [official foreground acceptance and limitations](GuardME_Part6D_Official_Finalization_and_GitHub_Backup_Report.md).

30 December 2026 · Local feature/part-6d45-test-fall · Foreground Test Mode only

## Source and scope

Isolated Part 6D worktree from eb14969, following assessment 389c53f and detector 0f13939. Implementation and tests are committed at a461eca. The accepted 6C tag and the experimental recovery 7da8f57 remain separate. No branch switch in the original checkout. No GitHub push.

Recovered the row in lib/features/guardian.dart from the original implementation. Safety Features retains Voice Detection, its enrollment action, the violet Icons.personal_injury_outlined **Hard Fall Detection** setting and then Motion Detection. The existing settingSwitch, dividers and status tile styling remain. The short description names Test Mode because the original locked-screen promise would be inaccurate. AI Guardian Status adds the original item after Motion. It uses Off, Starting, Paused, Unavailable, Monitoring - Test and SOS in progress. A paired observation within the last second is required for the active label. SMS permission does not control this test switch.

**Opt-in decision.** Arming lasts for this Activity only. The old guardian/fallLive and automaticCountdownV1 preferences are neither overwritten nor imported as consent. Fresh launch and leaving Test Mode turn it off. Focus loss, pause or destruction interrupt pending work, unregister listeners and invalidate the session. Returning to eligible foreground focus can resume a still-enabled session. No new service, notification permission, locked-screen activation, reboot receiver, background microphone or wake lock. Keep original experimental services and research for 6E. Future background resumption must require fresh paired evidence.

## Android processing

Under android/app/src/main/kotlin/com/example/guardme/, FallMonitor implements the SensorPort and uses Qualification, SensorSession and the optimized FallEpisode. MainActivity joins this to guardme/motion and guardme/fallTest. Only the optimized implementation is instantiated in production. The original HardFallDetector and its comparison adapter remain under test/native. No detector threshold changed. The 76 replay rows match the prior comparison exactly.

One fall listener object registers for the accelerometer and gyroscope, requesting 20,000 microseconds and zero batching latency for each. Motion retains its original accelerometer subscription. With neither feature the two consumers request nothing. Motion alone uses its own listener. Fall alone has two sensor registrations. Both together use two accelerometer subscriptions and one gyro subscription. The deliberate extra subscription isolates ownership and prevents a fall stop from shutting down accepted shake monitoring. The fall observer uses a private ShakeDetector at the sensitivity sampled on start. Its detections cannot invoke Motion SOS. No production ShakeDetector, VoiceMonitor or enrollment code was edited.

The sensor layer orders monotonic events, copies xyz, limits each ring to eight readings, rejects invalid data, resets on gaps over 120 ms and checks the 200 ms maximum age at processing. Registration failure unwinds partial resources. A stopped callback target cannot feed a replacement. A new countdown or eligible restart uses a new detector. No raw sensor stream is stored in history or transmitted.

## Simulation and authorization

Recovery ShakeAlert required armed and automatic consent for non-shake alerts, but armed excluded Test Mode. The new path has a separate test permission and no live capability. Existing shake arming and consent remain unchanged.

1. Only an explicitly enabled, focused, unlocked, interactive Test Mode candidate can pass the existing sosBlocked checks. ImpactTicket holds a distinct owner in SosGate, checks a single claim, and expires an unpresented request after three seconds. Monitoring stops while it owns the sheet. Existing cooldown, competing tickets and Flutter's modal guard remain in force.
2. lib/main.dart handles the native candidate without a manual tap. SosTrigger.impact retains its serialized identity. The existing SosSheet checks the ID and visible route before starting the configured 3/5/10-second countdown. The native cue follows existing notification volume, ringer and interruption policy. Cancellation, focus loss and disabling invalidate pending work. The gate is released before voice checks whether to resume.
3. SosCoordinator checks the saved mode and native ticket on expiry. With selected recipients it uses the existing location and recipient checks, then the simulation dispatcher only. Without contacts it completes an empty rehearsal after validating eligibility. AndroidSmsDispatcher rejects impact, supportsLiveTrigger excludes it, and native EmergencySms rejects impact source or detector tags. The impact reservation cannot act as a manual or voice owner. No alternate SMS dispatcher or injection method is shipped.
4. History uses one encrypted event ID and the existing impact method, now labeled Hard Fall Detection. Cancellation and simulation keep test=true. Rejected candidates do not start a record. EmergencyEvent.counted excludes test records. Existing filters, receipt accounting, deletion and Safety Analytics remain in place.

## Automated verification

| Final checks | Passed |
|---|---:|
| Flutter, including 17 new tests | 324 |
| Existing native suites and checks | 194 |
| Benchmark tooling | 7 |
| Internal package checks | 13 |
| Preserved original detector suite | 1 |
| Sensor and lifecycle checks | 27 |
| Asserted optimized replay cases | 62 |
| New native gate checks | 10 |
| **Total** | **638** |

Final failures 0, skipped 0, interrupted 0. Static analysis clean. The 14 other replay cases are exploratory or open and excluded from the pass count. The right-edge alignment check targets the restored rightmost Hard Fall tile instead of Motion, retaining its one-pixel tolerance. The two light/dark voice layout checks now include the restored switch in their exact order expectation. All voice assertions remain. No previous test was removed.

Evidence comes from tool/check_sensors.ps1, tool/kws/check_stream.ps1, tool/kws/test_bench.py, flutter analyze --no-pub, the full single-worker Flutter suite using --dart-define=REPLAY_TICKET=1600, a focused 16-test rerun and tool/check_release.py. The native replay drove a synthetic low/turn/impact/quiet sequence through the production session, optimized detector and ticket. The resulting ID 1600 was passed into the Flutter test channel fixture. Flutter tests exercise duplicate delivery, stale claim, invisible presentation, interruption, cancellation, completed simulation, mode change, historical label and test exclusion. The channel and Android services are mocked on the Flutter side. This is linked test evidence across a simulated bridge, not a physical fall or an on-device end-to-end replay. Gate tests cover manual, voice, shake, widget, tile and cooldown. Audible sound output cannot be established by widget tests.

The initial full Flutter run ended with 312 passes and 11 failures. A new awaited platform policy call delayed unrelated saves in tests. Policy updates now run without blocking existing settings operations. The new fake platform needed a voice-sheet close response. Two prior tests still expected the old three-row layout. Those issues were corrected and the pre-alignment rerun passed 323/323. After the layout correction, a 323-pass, one-failure run highlighted the old rightmost-tile expectation. The updated six-test Guardian suite passed, followed by a complete 324/324 Flutter rerun. Formatting diagnostics in main.dart and the new test were corrected. The final test-only brace change was followed by clean analysis and the focused rerun.

## Vivo V2061 review

The first verified release, SHA-256 8307489ea4e30fc160acaffb027b261449e1004c4b8db6d8e43cdf718de277a3, was installed with adb install -r. The installed base APK digest matched and Android reported a successful cold start in 2,906 ms. The initial automatic approval review blocked installation despite the pasted authorization. The owner explicitly reconfirmed the update and launch. No uninstall, reset or account access occurred.

The original on-device APK was 56,298,949 bytes, SHA-256 ca36947eec472aa0b55f369cc5a9a0db076f3098433f2dc8a1b6977d99f68992. The first verified build was 56,393,861 bytes. Both are com.example.guardme 0.5.0 code 3. Android signature verification matched the certificate, package metadata and declared permissions. Existing private storage and encryption identifiers were unchanged. No voice templates, contacts or messages were extracted. Existing data compatibility is based on the in-place update, unchanged storage and app review. Individual encrypted objects were not inspected or compared.

Test mode was already on. Voice was inactive, Motion and fall were off. The original Safety Features order, violet icon, switch and compact wording were visible. Enabling the switch registered both sensors. Home showed Monitoring - Test. The first layout retained three columns, leaving the fourth status on a separate row. The final alignment correction uses the original four columns at normal width with a two- or one-column fallback for larger text. The correction only changes Flutter layout and a regression test.

| Configuration verified via Android sensorservice, scoped to the app UID | Result |
|---|---|
| Fall only | One fall connection with one accelerometer and one gyro, 20,000 µs and zero requested batching each |
| Fall plus Motion | Two listener connections, one shared device accelerometer with two subscriptions and one gyro subscription |
| Fall off, Motion still on | Both fall subscriptions released. Motion retained one accelerometer and Home showed On |
| Both off | Zero app sensor connections. Home returned to Inactive and fall Off |

**Short hardware measurements on the first installed release.** Four Android sensor-service recent-event snapshots during fall-only foreground operation provided aggregate event times. These are platform streams. They do not measure every callback delivered to GuardME. No raw traces retained.

| Stream | Intervals | Mean / median ms | Min–max ms | Effective Hz |
|---|---:|---:|---:|---:|
| Accelerometer | 196 | 19.350825 / 19.350833 | 19.350781–19.350834 | 51.67738 |
| Gyroscope | 36 | 19.350775 / 19.350000 | 19.349895–19.351667 | 51.67752 |

Across 36 overlapping gyro timestamps the nearest absolute accelerometer timestamp offset averaged 4.8654 ms, median 4.8658 ms, maximum 4.8658 ms. This is independent of the detector's causal pairing. Its actual paired input is evidenced by the active status requiring recent synchronized samples. App memory snapshot PSS 131,100 kB and RSS 218,272 kB, including Flutter and all other active features. One CPU snapshot rounded to 0%. These are not isolated detector costs. Sensor startup time, callback latency distribution, processing time, queue high water, long-duration power, real physical shake and audible countdown were not measured on the phone. No installed synthetic trigger was used.

No user motion exercises requested. USB reconnect and installation reconfirmation were the only device-related requests. The controlled review used switch changes with no deliberate movement challenge. No real phone drop, fall or physical emergency activation. No live SMS, artificial history entry or Alerts Sent increment was requested or observed. No service or background monitoring work started.

## Limits and proposed 6D.6 scope

Eight supported sequences still passed and none of 19 synthetic ordinary/combined negatives classified. The stricter detector satisfied only 1/8 exploratory positive counts versus 3/8 originally. Low-gravity-free or low-turn falls and continued movement can be missed. Rotating drops and incomplete shakes can look like falls. The earlier raw shake control's non-finite-input edge case remains separate from this tested fall stream. No medical or real-world detection claim follows from these observations.

After approval, use short matched foreground sessions to measure delivered callback timing, per-event cost, queue use, startup and resource trends with Motion and enrolled Voice. Confirm physical shake priority and audible cancellation with a controlled Test Mode method. Keep automated replay separate from human-fall qualification. Avoid dangerous maneuvers. Preserve manual alternatives. Leave live impact dispatch and GitHub publication for separate 6D.7 authorization.

## Final release and closing state

Layout checkpoint a3a0cff restores the original four-column row at normal text size and adds a dedicated alignment test. The release command was flutter build apk --release --no-pub with the existing private local configuration supplied by file. The final package at build/app/outputs/flutter-apk/app-release.apk is **56,393,861 bytes**, **94,912 bytes larger** than the previously installed 6C APK. Its SHA-256 is **8aa074bc5dc61249ffce3e2710f59975a44c34242b5eef5f1ee7e4ce493ae4bb**. Both installation steps used the same application ID, version, certificate and permission set. The example package ID and debug signing certificate remain internal distribution limits. The release is non-debuggable.

The release checks found the mapped DEX definitions for FallEpisode, SensorSession, FallMonitor, ImpactTicket, Guardian and MainActivity. R8 inlined Qualification.start and stop, confirmed by mapping entries. Verified channel and status strings in DEX, plus the settings, impact presentation and test-only text in Flutter AOT for arm64-v8a, armeabi-v7a and x86_64. No historical detector in the production mapping and no Whisper class or package asset. Only the three Flutter libraries changed between the reviewed build and the aligned build. Android DEX bytes were identical.

The corrected release was installed in place and the installed base APK matched the final digest above. Cold launch took 2,958 ms. On the final release all four status items shared one row. Repeated the switch and monitoring check. One listener registered both streams and the native pair-dependent status went from Off to Monitoring - Test and back to Off. Both sensor subscriptions disappeared after disabling. Test mode was visually confirmed on, Voice inactive, Motion off as originally found, no active fall countdown, zero GuardME sensor connections. No emergency SMS was sent. Audio output and actual emergency behavior under physical movement remain unqualified.

Original checkout status matched the saved 50-path list. Accepted tag part-6c-foreground-accepted remains aaff98fad87923fcb4c4dad283ae7b6f9024c2b9. No recovery archive, tag, historical detector, encrypted enrollment or background experiment was edited. Only this isolated local branch received commits. Stop here pending approval of 6D.6.
