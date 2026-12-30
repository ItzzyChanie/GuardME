# GuardME Part 6C.8 | Foreground voice SOS

The owner accepted this implementation on 30 December 2026 for personalized foreground use. Recovery tag `part-6c-foreground-accepted` follows `part-6b1-accepted`.

## Technical summary for the thesis

GuardME uses **Offline personalized emergency keyword recognition using Mel-Frequency Cepstral Coefficients (MFCC) and Dynamic Time Warping (DTW), with adaptive audio processing and positive-versus-negative acoustic reference matching.**

MFCC represents short-time spectral characteristics compactly. DTW aligns feature sequences spoken at different rates. This combination supports direct comparison with a small personal reference set on the phone without a network transcription service or training a new model. Enrollment saves three accepted feature templates for one phrase. Android Keystore protects the key used for AES-GCM authenticated encryption. Optional negative references belong to that profile. The evaluated profile uses Tulong with Tulog and Kulong as confusable words. Monitoring decrypts and validates the saved set for an explicit session. It does not learn from detections, rewrite the profile, export templates or place recordings in history.

Foreground capture requests Android noise suppression where available. Adaptive noise estimates, speech onset and release rules, pre-roll and sustained-noise recovery delimit candidate speech. The matcher compares personal examples and checks competing negative references. Rejected, clipped or capped segments cannot open an SOS. The same thresholds and feature format apply as in Part 6C.7.

## From recognition to delivery

1. Voice is optional and initially off. Switching modes invalidates the session. A live start requires the release UI, an explicit switch gesture, foreground focus, an unlocked interactive display, microphone permission and successful profile loading. The existing Settings and Guardian layouts report native capture state and explain missed and accidental triggers.
2. The monitor issues a short-lived candidate ID. The app claims it within two seconds under the shared cooldown and exclusive SOS reservation. Capture closes before the original sheet and audible cue. No recognition callback has an SMS API.
3. Visible presentation starts the native gate and configured Flutter countdown. Cancellation, interruption and mode changes invalidate the attempt. A rehearsal remains simulation-only. Closing the sheet can resume authorized Test Mode capture. Live listening requires a fresh switch gesture after closure.
4. The shared coordinator checks initial and current SMS consent, saved mode and the intersection of selected contacts. The existing location provider, timeout, last-known and encrypted cache policies, precision, timestamp, link-free body and single-segment checks remain in place. Each destination is checked against fresh settings, permission, service, cooldown and default SMS subscription. Native submission requires a matching reserved live session, foreground presentation, microphone permission, elapsed countdown and the same event ID. Existing recipient and phone deduplication applies. No automatic resend or Internet fallback was added.
5. History records Voice Detection, time, mode, state, location availability and per-recipient results under one event. Android sent and delivery callbacks reconcile separately. Alerts Sent counts a unique live event with at least one successful sent callback. A simulation, rejected candidate or cancellation before submission adds zero. Human confirmation is separate from carrier reporting.

## Scope and limitations

Prior Vivo trials established some foreground Tulong activations and misses. Direct wind or a fan aimed at the microphone can obscure speech. Overlapping voices, television dialogue and room noise can interfere. False positives and missed commands remain possible. Matching cannot authenticate the speaker. General recognition across six phrases and bilingual reliability remain unqualified. The controlled send establishes the tested scenario only. Further work could measure false triggers and misses across users and environments. Background, other-app, reboot, swipe-away and locked-screen operation remain outside scope pending Part 6E.

## Physical acceptance on Vivo V2061

The in-place update preserved the three positive and two negative encrypted references. The app loaded the saved profile without retraining. Settings displayed actual microphone capture. A natural Tulong opened the original sheet in Test Mode. The owner heard the countdown and cancelled. No new SMS use was observed and Alerts Sent stayed unchanged. Simulation completion was also covered by automated tests and prior physical trials.

For the authorized live trial, switching off Test Mode left voice inactive until explicitly enabled. The owner reported three utterances. The monitor accepted one candidate and presented one sheet. A preceding ambiguous segment was rejected. Individual earlier segments cannot be attributed to particular utterances. The owner saw the voice sheet and heard the three-second countdown finish.

| Evidence | Observed result |
|---|---|
| Recognition and activation | One accepted candidate and one shared SOS countdown |
| Emergency History | Voice Detection, completed countdown and device location source |
| SMS dispatch | One confirmed send to the only selected recipient |
| Android delivery report | Unconfirmed at the last check |
| Recipient confirmation | The owner confirmed the intended recipient reported exactly one message |
| Duplicate alerts | No duplicate reported and no automatic resend |
| Safety Analytics | Alerts Sent increased from 1 to 2. Safe Arrivals remained at 1 |
| Safe state | Test Mode restored, listening off, microphone released and no countdown |

This trial verified one complete path. It does not establish a recognition rate, first-attempt reliability or operation on a locked phone. The finalization rerun used mocks and did not require a new installation, recording or SMS.

## Verification and recovery

The original 6C.8 internal release was 56,298,949 bytes, package `com.example.guardme`, version 0.5.0 build 3, minimum SDK 24 and target SDK 36. The device build used the existing internal signing identity. No APK or provider configuration is distributed in this source backup.

The original verification passed 521 checks. Independent finalization results are recorded below.

The independent rerun passed Flutter analysis and all 521 checks.

| Suite | Passed |
|---|---:|
| Flutter regression tests, including 12 additional voice cases | 307 |
| Base Kotlin suites | 9 |
| Streaming and noise handling | 47 |
| Bilingual recognition | 48 |
| Enrollment and persistence | 45 |
| Monitor and capture lifecycle | 23 |
| Negative references | 22 |
| Benchmark tooling | 7 |
| Internal APK checks | 13 |

Release compilation succeeded. The independent build matched the installed build in size, package, certificate, SDK levels, permissions and architecture set. The APKs have different hashes. Member differences were confined to Flutter and JNI libraries on three architectures. Executable code sections matched. Differences included build identifiers and Flutter read-only data containing distinct checkout names. DEX and Flutter AOT verification passed for arm64-v8a, armeabi-v7a and x86_64. The default package and debug signing identity remain blockers for public app distribution.

For a local rerun, resolve packages and run `flutter analyze --no-pub` followed by `flutter test --no-pub --concurrency=1 -r expanded`. With JAVA_HOME and cached Kotlin dependencies available, run `tool/kws/check_stream.ps1`, `tool/kws/compile.ps1` and `python -B tool/kws/test_bench.py`. Build the release with a private local provider configuration. Run `tool/check_release.py` with the Android build-tools and configuration paths, followed by `tool/kws/check_enrollment_apk.py`. Keep outputs, keys and recordings local.

The historical models, raw captures and local recovery archives are excluded. The test tools under `tool/kws` are separate from the app. The earlier diagnostic microphone class has no production registration. See the [roadmap](GuardME_Part6C_Roadmap.md) for deferred work.
