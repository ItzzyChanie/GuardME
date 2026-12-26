# GuardME 6A and 6B recovery review · 26 December 2026

Local review branch `recovery/part-6ab-2026-12-26` in the sibling GuardME_6AB_recovery worktree. Base `e0ba608d4da5d806a85be38d1c2b7d6c653b8fea` (part-5g-accepted). Original main started with 27 tracked changes, 22 untracked files, nothing staged. No installation, device interaction for SOS, live messages, remote writes, official tags or integration.

## Environment

No Flutter or Dart processes appeared in the initial check. Both existing SDK locks opened exclusively and were closed without deletion. The earlier attribution to VS Code was unproven. With the extensions disabled and commands running as the SDK owner, flutter.bat --version returned Flutter 3.41.5 stable and Dart 3.11.3. Doctor reported Android 36.1.0, all licenses accepted and no issues. No SDK upgrade, cache clearing or dependency upgrade. Tests used one worker. Builds used the existing ignored provider config by path. Keep the compiled APKs private.

## Owner evidence

The owner accepted manual Safe Arrivals on a Vivo V2061, including encrypted timestamp persistence across reopen and reboot, deletion, confirmation, concurrent submissions, storage errors, dark mode and large text. Opening the screen records nothing. Check-in does not access location, notify contacts, send SMS, sync to a server or run automatically.

The owner confirmed live recipient receipt for manual, shake, Home widget and Quick Settings after renewing TNT with All Net 20. Earlier All Net 99 success, failures after expiry and recovery after renewal suggest an allowance issue. Missing callbacks leave submission unknown. Android code 16 indicates a modem error and does not establish a balance diagnosis. Cellular service and sufficient credit or SMS benefits remain necessary. The Home amount is a reminder, not a carrier balance check. These observations concern the owner's earlier build. No live evidence was collected on the reconstructed APKs.

## Classification of the original changes

Files below use their project-relative names. Android Kotlin names are under android/app/src/main/kotlin/com/example/guardme.

| Scope | Files and separation |
| --- | --- |
| 6A | lib/features/arrivals_page.dart, lib/services/arrivals.dart, test/arrivals_test.dart as supplied. lib/features/dashboard.dart keeps the 5G controls and adds the two check-in entry points and live totals. |
| Shared Home | dashboard.dart also gains a static SMS load reminder and Alerts Sent tooltip in 6B. Omit animated scrolling, spacing changes and SIM polling. test/safety_test.dart and the Home arrow portion of test/guardian_test.dart stay local. |
| 6B native | SmsDiagnostics.kt scopes callback intents and moves routeSms to ReceiptPolicy.kt with test/native/ReceiptPolicyCheck.kt. EmergencySms.kt retains exception diagnostics only. Preserve the foreground host, default SIM and gate checks. EmergencyHistory.kt remains at 5G because its edits broaden the host and add background logging. |
| 6B Flutter | lib/services/emergency_sms.dart retains the eight initial status polls, reconciliation and failure detail. lib/services/history.dart replays queued changes and counts confirmed IDs. lib/services/sos_coordinator.dart subscribes to late history for an open primary sheet. lib/features/sos/sos_sheet.dart keeps shake guards, restricted shortcuts, diagnostics and visible countdown. Preserve baseline disabled trigger placeholders. Omit detector routing and offline completion hooks. |
| 6B tests | test/emergency_sms_test.dart, test/history_test.dart, test/sos_test.dart, test/safety_ui_test.dart cover simulated triggers, outcomes, history and countdown. Omit detector readiness retry, Guardian tile and unrelated format changes. |
| Outside narrow SMS scope | lib/features/sms_setting.dart, lib/services/link_free_sms.dart, test/link_free_sms_test.dart, carrier lookup, additional phone permission, SMS composer, shorter production opening and 155-unit limit remain local. Keep the matched 5G formatter and native validator together. |
| 6C | android/app/build.gradle.kts, android/app/src/main/cpp/{CMakeLists.txt,speech.cpp}, assets under android/app/src/main/assets (ggml-tiny-q5_1.bin and both Whisper licenses), Enrollment.kt, GuardianVoice.kt, LocalSpeech.kt, SpeechWindow.kt, VoiceDiagnostics.kt, lib/features/more.dart, test/native/{EnrollmentCheck,SpeechWindowCheck}.kt. |
| 6D | Guardian.kt, HardFallDetector.kt and test/native/HardFallDetectorCheck.kt. |
| Shared experimental | android/app/src/main/AndroidManifest.xml, BackgroundAlert.kt, MainActivity.kt, ShakeAlert.kt, lib/main.dart, lib/features/guardian.dart and detector tests in test/guardian_test.dart. No added service, boot receiver, microphone, full-screen or sensor routing. |
| Local records | GuardME_Part5_Part6_Handoff.md, GuardME_Part6A_Report.md, guardme-logo.png and docs/internet-alert-fallback.md remain in the original. Relay work deferred for cost, infrastructure, privacy, abuse prevention and maintenance. |

## Verification method

Each state used flutter analyze, flutter test --no-pub --concurrency=1 -r expanded, Kotlin compilation and execution with the Gradle-bundled JVM compiler, then flutter build apk --release --no-pub and tool/check_release.py with Android Build Tools 36.1.0. No device deployment. The seven native programs exercise CompassHeading, MotionStats, ReceiptPolicy, ShakeDetector, SosGate, TileRequest and WidgetRequest. The release checker covers signature validity, debugging disabled, launcher, archive, excluded config/keystore files, branding, ARM64, configured providers and absence of map timing markers across three ABIs.

The baseline secure-storage path for contacts and saved location was unchanged. Android emergency history still uses Android Keystore and AES-GCM. The retained production count uses a set keyed by event ID, requires an Android sent success (-1) for at least one recipient and excludes test events. Delivery alone does not count. Deletion changes the total. Callbacks received during the initial snapshot are replayed. The first eight 750 ms checks poll results only. There is no automatic retransmission. Delayed results depend on Android reporting them and on the retained record.

## Before official acceptance

Run a focused Vivo comparison on the proposed internal 6B build if approved. Check Home card navigation, load text and layout with enlarged text. Verify manual and foreground shake countdown, Cancel and Test Mode. Verify the widget and Quick Settings restricted countdown, cancellation and cooldown. Review the message preview for the 5G wording, location fallback and segment length, and the configured default SIM. Background shake retains 5G notification behavior. Locked and unplugged Vivo monitoring can miss events. No voice, fall or unattended dispatch acceptance is implied. A true production callback and recipient receipt on this exact binary require separate authorization if needed. Existing owner evidence stands for the earlier build.

## Reconciliation plan

After review, preserve a fresh local snapshot of the original including all untracked sources and assets. Keep private configuration out of Git. Base a separate integration branch and worktree on the reviewed 6B commit. Compare the original with the common 5G base and the two commits. Port only remaining deltas, reviewing mixed dashboard, coordinator, SMS, history, native guards and manifest hunks individually. Compare assets and licenses by hash. Run the full suite, all ten native checks and a private build there before changing the original checkout. Do not merge directly into dirty main. Keep 6C and 6D experimental, 6E background reliability and 6F integration pending.

## Local results and proposed tags

| Check | 6A | 6B |
| --- | --- | --- |
| Analysis | Clean, 29.6 s | Clean, 60.4 s and final 19.4 s |
| Flutter suite | 242 passed, 0 failed in 3m23s | 251 passed, 0 failed in 3m21s |
| Kotlin programs | 7 passed, 0 failed | 7 passed, 0 failed |
| Release Gradle task | Success, 607.9 s | Success, 312.1 s |
| Internal package checks | 13 passed, 0 failed | 13 passed, 0 failed |
| APK bytes | 56,036,505 | 56,052,889 |
| Proposed tag only | part-6a-accepted | part-6b-accepted |

- `911743456d7c59e1f6c07b8b01e2ec5e30b205af` — Part 6A: Add encrypted manual Safe Arrivals and Home check-in history
- `8f815dbca5c9ba1244562a74a8109e029df5c996` — Part 6B: Reconcile late SMS callbacks, count confirmed alerts and keep countdown visible

The 5G shake heading was restored as the 6B suite started. A separate final run of sos_test, safety_ui_test and emergency_sms_test passed 83/83 in 28 seconds. This overlaps the suite. The 6B APK includes the restored heading. Simulation covers one handoff per manual, shake, widget and Quick Settings activation. Five arrivals tests cover secure persistence, concurrent writes, storage errors, Home and accessible deletion. Git diff checks passed with line-ending warnings only. No new live detector triggers. No official tags created. All ten original tags remain local.

Local APKs and SHA-256 digests, excluded from Git and subject to build cleanup

- `build/guardme-6a-898b2181.apk` — `898b21815d3495888f8f7adf520e0269637df0929cef29baa49db4513c05c391`
- `build/app/outputs/flutter-apk/app-release.apk` — `870f80375cbd5e6773d3fd7c37783bd5c199c631d33222bf7b649df5bf296616`

Both identify as com.example.guardme 0.5.0 build 3. Debug signing and example ID block public distribution. The first build printed Java 8 source/target and geolocator deprecation warnings. AAPT permission listings matched exactly, with the unchanged 5G manifest and the app-specific receiver permission. No packaged Whisper, ggml, libspeech or voice-diagnostics names. No phone-state or microphone permission added.

Persistent backup at `C:/Users/Jefferson/GuardME_recovery_backup_2026-12-26.tar.gz` has SHA-256 `3900a1911102aa6986761abb669508f7430964eee05d84c359eb35d120794150`. All 208 original tracked and non-ignored untracked files matched the archive byte for byte after verification. The ignored provider configuration was excluded and remains in the original. Original HEAD and change counts unchanged. The original mixed experimental tree was not built in this recovery run.
