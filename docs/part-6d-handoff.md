# Part 6D.0 assessment handoff

> Historical milestone evidence. Scope and pending actions below refer to that stage. See the [official foreground acceptance and limitations](../GuardME_Part6D_Official_Finalization_and_GitHub_Backup_Report.md).

Start from `part-6c-foreground-accepted` after authorization. The original experiments are preserved separately in local recovery commit `7da8f57` and the December 30 recovery archive. The local commit is not an ancestor of the published source. Use a read-only comparison first.

## Original sources

Kotlin paths below are relative to `android/app/src/main/kotlin/com/example/guardme/`.

- `HardFallDetector.kt` integrates gyroscope samples and checks acceleration, rotation and stillness. `Guardian.kt` manages both sensors, signal freshness, shake precedence and activity state.
- `MainActivity.kt` exposes the fall setting. In `lib/features/guardian.dart`, the violet `Icons.personal_injury_outlined` switch sits between voice and motion. The original Guardian tile distinguishes unavailable, waiting, active and off. Review `test/guardian_test.dart` alongside the UI.
- Trace impact routing through `ShakeAlert.kt`, `lib/main.dart`, `lib/features/sos/sos_sheet.dart`, `lib/services/sos_coordinator.dart` and `lib/services/history.dart`. Preserve the accepted foreground voice gate and existing SMS consent.
- `test/native/HardFallDetectorCheck.kt` exercises synthetic ordinary motion, isolated impact, missing rotation, the intended sequence, continued movement, repeated output and a sample gap. These historical tests are outside the 6C totals.

## Detector as preserved

The detector requires fresh samples within 120 ms. Acceleration below 0.62 g for at least 80 ms opens a 550 ms impact window. Impact is at least 2.6 g. Integrated rotation must reach 0.65 radians. Stillness requires spin at most 0.35, acceleration within 0.8 to 1.2 g and change at most 0.14 g for 900 ms within 2,400 ms after impact. These are experimental settings with no physical qualification implied.

## Assessment decisions

First compare the original fixtures and current sensor lifecycle. Check missing hardware, stale samples, competing shakes, false alarms, consent, cancellation, cooldown and test-only execution. Decide which subparts can be consolidated after examining those results. No fall detection or live impact dispatch is enabled by Part 6C.

Reserve service restart, screen-off handling, background microphone use, wake locks, battery guidance, boot warnings and full-screen notification actions for Part 6E. Local references include `GuardianVoice.kt`, `BackgroundAlert.kt`, `Guardian.kt`, the original manifest and `automaticMain` in `lib/main.dart`. The internet alert proposal remains local research. No relay was integrated.
