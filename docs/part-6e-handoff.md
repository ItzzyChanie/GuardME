# Part 6E handoff — Background Protection assessment

**Status on 31 December 2026** — Assessment has not started. Part 6D accepts foreground integration only. Start from [the accepted source](https://github.com/ItzzyChanie/GuardME/tree/part-6d-foreground-integration-accepted) after separate authorization. See the [acceptance report](../GuardME_Part6D_Official_Finalization_and_GitHub_Backup_Report.md) and [preservation record](part-6d-preservation.md).

## Inventory at the acceptance boundary

Android source names below are relative to `android/app/src/main/kotlin/com/example/guardme`. Local-only files refer to the private recovery inventory. They are not dependencies of the published application.

|Status|Component|Boundary to preserve|
|---|---|---|
|Accepted|Guardian.kt, GuardianService, MotionStats, ShakeDetector and ShakeAlert|Motion opt-in, accelerometer, service notification, screen broadcasts, wake-lock handling and shake arbitration remain. The service uses specialUse, stopWithTask=false and START_NOT_STICKY. A service declaration alone does not establish recovery after termination.|
|Accepted|CancelShake, notification review, SosGate, SosTile, LockedTileConfirmation, SosWidget and MainActivity|Retain the existing pending shake ticket, cancellation, explicit shortcut starts, locked-tile preference and shared countdown. A shortcut permission does not authorize a detector to appear over the lock screen.|
|Accepted|VoiceSetup, VoiceMonitor, MonitorGate, AudioSession, SpeechStream, VoiceVault and EnrollmentDraft|Personalized foreground Tulong with MFCC and DTW, encrypted positive and negative references, foreground presentation checks and audio release. Keep the existing microphone owner and avoid competing capture.|
|Accepted|FallMonitor, SensorSession, FallEpisode and ImpactTicket|Activity-bound opt-in. Pause and invalidate on focus or lifecycle loss. A new session must acquire fresh paired data. Monitoring is not rearmed silently after a mode change.|
|Accepted|LocationRefreshService, location fallback and consent|The location service has its own lifecycle and stopWithTask=true. Its presence does not imply background detector coverage.|
|Implemented, conditional or inactive|Guardian service start/stop, notification permission, battery settings link, screen timing and interruption status|These paths depend on explicit settings and platform state. Keep them dormant when disabled. Check actual service and recent signal state before reporting protection.|
|Experimental, private|GuardianVoice.kt, VoiceService, original manifest and native microphone path|Legacy service and recognition experiments are preserved with the old sources and licenses. Do not reintroduce Whisper, its model or its permissions. Assess how the accepted foreground audio pipeline could safely release ownership.|
|Experimental, private|Original Guardian.kt, HardFallDetector.kt and ShakeAlert.kt|The old service used persisted fall intent and sensor registration. Compare lifetime and cleanup only. The synchronized detector and foreground guards remain authoritative.|
|Experimental, private|BackgroundAlert.kt, CountdownActivity, original MainActivity and automaticMain in lib/main.dart|Prior notification, locked-window, cross-app and countdown experiments. Audit their entry points and cancellation semantics before considering reuse. Do not let them dispatch independently.|
|Experimental, private|GuardianReminder and original boot receiver|The historical boot path warns about interrupted protection and directs the owner to reopen the app. It does not establish automatic rearming.|
|Pending recovery review|Mixed experimental changes in the original checkout, tests, battery guidance and service recovery|Compare individual files with local recovery commit 7da8f57 and the December archives. Distinguish features already replaced by accepted work from missing experiments. No merge of the pending checkout is authorized.|

Regression anchors include `test/native/MotionStatsCheck.kt`, `ShakeDetectorCheck.kt`, `SosGateCheck.kt`, `MonitorCheck.kt`, `StreamingCheck.kt`, `EnrollmentCheck.kt`, `SensorSessionCheck.kt`, `ImpactTicketCheck.kt` and the Guardian, voice, fall, history and SMS widget tests. Private SpeechWindow and historical enrollment tests stay with the original experiment.

## Recommended first assessment

Begin with a read-only lifecycle matrix on the accepted build. Record Android version, target SDK, Vivo firmware, battery policy and permission state. Use separate columns for requested protection, service state, recent samples, recognizer execution, visible presentation, cancellation, resource release and recovery. A missing observation is unknown. Keep SMS simulated during assessment.

1. **Foreground to another app.** Which focus and pause transitions stop voice and fall detection? What does Motion continue to observe with Background Protection on and off? What changes when using Home, switching applications or minimizing GuardME?
2. **Task and process loss.** What survives a swipe from Recents, process reclamation, explicit force-stop and reboot? Can an interruption be reported without promising continuous protection? Which restart or boot paths require a fresh user action?
3. **Android restrictions.** For each supported Android version, which foreground service types, declarations, start contexts and while-in-use microphone conditions apply? When must capture stop? Can a notification be posted if its permission or channel is disabled? Check the applicable Android documentation before selecting an implementation.
4. **Locked and screen-off operation.** What happens to sampling cadence, gaps, CPU sleep and audio ownership during screen-off, keyguard, unlock and competing calls? Does a partially observed episode get discarded? Measure battery cost and thermal effects over time, including Vivo battery restrictions and process management.
5. **User control.** Which notification review and cancellation actions are supported over another app or keyguard? When is full-screen presentation permitted? If a visible cancellable countdown cannot be guaranteed, how will the app prevent a silent live handoff? Test expired and duplicate actions.
6. **Arbitration.** Can manual, widget, tile, voice, shake and impact requests share one event, one countdown, the existing cooldown and one submission per eligible recipient across engines? Recheck mode, consent, current SIM and contacts at dispatch. Preserve replay isolation.
7. **Honest status.** Compare switch state to actual service, microphone and sensor activity. Specify when to display starting, monitoring, paused, interrupted, unavailable or off. Verify cleanup after every transition before estimating reliability.

Produce a gap list and a proposed test plan before implementation. No new background permissions, monitoring, emergency UI, SMS tests or automatic restart were introduced by this handoff.
