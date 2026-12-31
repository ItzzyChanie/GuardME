# GuardME Part 6D.2 + 6D.3 — Algorithm optimization and false-positive verification

> Historical milestone evidence. Scope and pending actions below refer to that stage. See the [official foreground acceptance and limitations](GuardME_Part6D_Official_Finalization_and_GitHub_Backup_Report.md).

## Reference recorded before editing

Start at fbe68eb in the isolated Part 6D worktree. Reuse d51bc25 (detector and original test from 7da8f57) and 8744a67 (synchronization). Reviewed the 6D.0 and 6D.1 findings. Keep test/native/HardFallDetector.kt and its check unchanged as a runnable control.

The 6D.1 pipeline orders two eight-slot queues by sensor time, gyro first on ties. It rejects >200 ms age and >120 ms discontinuity and divides the three-axis acceleration norm including gravity by 9.80665 m/s². The original integrates gyro axes in rad/s multiplied by actual seconds. The resulting vector norm approximates rotation, not absolute orientation. There is no gravity-based pose comparison, rotation vector, fusion or intrinsic shake veto.

Original progression is idle → below 0.62 g for ≥80 ms → armed through 550 ms after the last qualifying low → one sample ≥2.6 g → observe for ≤2,400 ms → one Boolean hit after ≥900 ms continuous quiet. Quiet requires accumulated turn ≥0.65 rad, spin ≤0.35 rad/s, 0.8–1.2 g and consecutive magnitude difference ≤0.14 g. Motion restarts the quiet timer. A failure can recover before timeout. Without low g or turn there is no classification.

A new low run clears rotation but can inherit an earlier deadline. A prolonged low run can extend indefinitely. A late turn can supply missing evidence during quiet assessment. Additional impacts interrupt quiet but inherit turn. Success clears the candidate without an episode lockout. The 6D.1 session replaces the detector after invalidation because original reset retains gyro time, spin and previous magnitude. Recovery Guardian checks shake first. The accepted app has no active fall consumer.

## Decision and scope

**Keep the revised detector experimental.** It fixed the tested window and shake conflicts but sacrificed two exploratory events. It still accepts a rotating phone drop and an incomplete shake after a fall-like onset. These measurements justify testing guarded presentation later, without claiming validated human-fall recognition. No APK installation or physical activity is needed now.

Local branch experiment/part-6d23-fall. Checkpoint 389c53f records the baseline above. Implementation 0f13939 adds test/native/FallEpisode.kt and FallReplayCheck.kt and extends SensorSession.kt and tool/check_sensors.ps1. This is a test-only derivative of the recovered low/impact/rotation/quiet logic. The original remains the default in the test pipeline. No existing test was changed or replaced.

## Revised progression and parameter review

One episode can be active. IDLE → LOW → ARMED → OBSERVE → RECOVERY → IDLE. An impact may arm and enter observation in one callback. WAIT_HIGH discards a prolonged low until support returns. All timing uses ordered sensor timestamps. No time elapses by counting callbacks. Expiry is checked on input, with no worker or timer. An invalidated session clears queues, timing, turn, quiet state and shake evidence. The result is an internal event count and a last outcome enum, without a score, retained trace or external action.

| Parameter | Original → revised | Evidence, rationale and risk |
|---|---|---|
| Low amplitude and duration | <0.62 g for ≥80 ms, unchanged | 79 ms rejected, 80 ms accepted with supporting evidence. No allowance for slides without unloading. |
| Minimum low observations | Effectively two → three including one interior reading | Two readings 100 ms apart no longer qualify alone. A single unobserved gap cannot establish a low run. This loses the sparse positive. Three does not guarantee continuity between readings. |
| Low run length | Unbounded → at most 550 ms from first to last low sample | Reuse one existing impact window as a provisional upper bound. The 620 ms run previously hit and now expires as incomplete. A real prolonged low may be lost. This is a bounded engineering policy, not an empirically optimal duration. |
| Impact window | 550 ms inclusive after last qualifying low, unchanged length | A second low run starts from scratch. The short overlapping run changed from one to zero. 550 ms still passes and 551 ms fails. A brief second dip may cancel a legitimate armed event. |
| Peak and contact | ≥2.6 g, one sample still sufficient with all other gates | A single spike alone fails. A broad 3-sample contact passes once. Separate threshold excursions before a decision now end as ambiguous instead of recycling the first turn. Bounces can hide genuine falls. 7.9 g passed, 9 g on one axis exceeded the test range and reset. Real clipping cannot be reconstructed. No new jerk or minimum peak-width gate, since the reference positive itself has one peak. |
| Turn | ≥0.65 rad, same integrated vector norm | Start at low onset, clip the first gyro delta to that onset. End at the first post-contact sample with spin ≤0.35 rad/s and 0.8–1.2 g, instead of updating throughout observation. An immediate turn still passes. A late unrelated turn no longer rescues an incomplete event. A pause before genuine repositioning may lose a hit. |
| Quiet | Spin ≤0.35 rad/s, 0.8–1.2 g, change ≤0.14 g, 900 ms continuous within 2,400 ms, unchanged | Limited motion passed at 940 ms. Repositioning passed at 2,020 ms. Persistent movement failed. Quiet starting 1,500 ms after impact barely passes, 1,520 ms fails. Brief quiet alone was insufficient. |
| Recovery | Immediate after success → through impact + 2,400 ms inclusive | Use the original observation horizon once for each accepted impact. Suppress another output after success, ambiguity, missing turn or shake during that horizon. The same double-event trace goes from two to one. This loses a distinct second event inside the window. Later episodes recover. No change to the SOS cooldown. |
| Shake | No veto in isolated baseline → private accepted ShakeDetector observation at selected sensitivity | Five alternating peaks, unchanged Low/Medium/High rules. A recognized gesture cancels the candidate and excludes buffered samples through the gesture time. May suppress a genuine coincident fall. Below-threshold sequences can still pass. |

The first revision froze turn at impact and missed a turn starting immediately afterward. Closing evidence at first near-rest restored that fixture (1,060 ms) and retained rejection of the later adjustment. The signed integration can cancel opposite turns and cannot establish final attitude. No yaw reference, gravity-direction comparison or rotation vector was introduced. The synthetic axes do not independently measure a person's pose. More complex fusion or replacing the turn requirement lacks evidence here.

**Alternative path evaluated and deferred.** The requested no-low-g positive and ordinary table placement intentionally have the same 0.82 g, 7 rad/s, 3.2 g contact and rest trace. Removing the low gate cannot separate them. A simple hit followed by quiet is similarly indistinguishable from the isolated spike case given only a threshold. Keeping the gate sacrifices supported descents, some collapses and some held or pocket falls. No alternative live or experimental trigger was enabled. The same reasoning applies to a rotating drop whose trace exactly matches the reference positive. Device stillness cannot establish injury.

## Direct replay results

Every row uses the same generated frames for both algorithms, the same 6D.1 queues, ranges, clocks and receipt rules. Nominal steps are 20 ms unless varied. Each trace starts with 25 resting pairs and ends with 130. Labels describe synthetic intentions only. No authorized paired physical traces were available. The five validation variations were added separately after the first comparison. They are additional engineering checks, not an independent population sample.

| Measure | Original | Revised |
|---|---:|---:|
| Supported fall-like traces matching count | 8/8 | 8/8 |
| Exploratory positives matching full count | 3/8 | 1/8 |
| Combined positive traces with any output | 11/16 | 10/16 |
| Combined positive traces with no output | 5/16 | 6/16 |
| Requested events missed, including second event | 5/17 | 7/17 |
| Ordinary negatives without output | 16/19 | 19/19 |
| False-positive ordinary traces | 3/19 | 0/19 |
| Shake conflicts with fall output across sensitivities | 3/3 | 0/3 |
| Open ambiguous traces producing a candidate | 4/6 | 2/6 |
| Control cases matching intended count | 24/30 | 30/30 |
| Additional validation cases matching count | 3/5 | 5/5 |
| Duplicate extras in designated one-episode control | 1 | 0 |
| Supported impact-to-first-decision median (range) | 940 ms (940–2,020) | 940 ms (940–2,020) |

The negative count includes three deliberately challenging overlap cases. The other 16 were already rejected. The isolated reference does not include recovery Guardian's external shake precedence, so this comparison does not establish three false alarms in the original application. A separate accepted ShakeDetector receives raw input in both trials. Its output count agrees across all 76 traces. The private observer does not replace or modify it.

**Two findings to retain.** The first test expected a Low shake 120 ms after a strong off-axis hit. The accepted detector reported zero gestures because the preceding peak affected the direction train. That original input remains in the open set, with a separated-peak ambiguity rejection. Starting the train after the 350 ms peak window verified actual simultaneous conflicts at all three sensitivities. Also, the raw independent shake control produced one gesture on the invalid-acceleration NaN trace in both trials. The synchronized fall path rejected that trace. Review finite-value validation separately before any shared production fanout. No physical incident or SMS was involved.

## Regression and resource evidence

Final run **611 passed, 0 failed, 0 skipped, 0 interrupted** under the existing suite counting convention. The 549 retained checks comprise 307 Flutter, 194 native, 7 tooling, 13 internal package, one unchanged detector suite and 27 synchronization/lifecycle cases. Added 62 asserted classification rows (8 supported, 19 ordinary, 30 control, 5 validation). The other 14 replays ran but do not count as passing classification assertions. Seven of eight exploratory targets missed their full count and six open cases have no ground truth. The benchmark and consistency assertions are not counted again. The initial Low shake expectation failure described above was resolved before the final run. Flutter analysis found no issues.

From the isolated root run flutter analyze --no-pub, flutter test --no-pub --concurrency=1 --reporter expanded, tool/kws/check_stream.ps1, python tool/kws/test_bench.py with the existing compiled helper, and tool/check_sensors.ps1 using JDK 21 and cached Kotlin dependencies. The last script prints the complete matrix and performance lines. tool/check_release.py rechecked the existing GuardME_6C_final internal app-release.apk with build-tools 36.0.0 and private local config. Its debug signing identity and example package still preclude public release. No new release build was appropriate because no production or packaging file changed.

| Laptop JVM measurement | Original | Revised |
|---|---:|---:|
| Timed callbacks after 100 warm-up cycles | 163,000 | 163,000 |
| Mean / median processing ns | 111.621 / 100 | 86.624 / 100 |
| Maximum observed ns | 74,500 | 652,600 |
| Thread CPU ns during timed loop | 15,625,000 | 15,625,000 |
| Timed thread allocations, bytes | 16,000 | 16,000 |
| Pairs incl. warm-up / interruptions | 97,800 / 0 | 97,800 / 0 |
| Outputs incl. warm-up / duplicates / missing pairs | 600 / 0 / 0 | 600 / 0 / 0 |

Single sequential JVM run on a repeating reference trace. Per-callback timing includes clock overhead. The revised maximum was higher. Scheduling, compilation and timer granularity limit interpretation. No speedup guarantee. Fixed storage is one candidate, one three-double turn vector, scalar timing and phase fields, one private shake observer for the revision and two eight-slot sensor rings (320 bytes primitive sample payload). Allocations exclude setup and benchmark arrays. Object footprint and process RSS were not measured. Clean-loop pair counts show no loss. Fault traces deliberately reject data, and the session counts interruptions rather than every discarded callback. No new Vivo acquisition, CPU, memory, battery, joint rate, delivery or accuracy measurement. The prior accelerometer-only 51.6809 Hz observation cannot qualify simultaneous delivery.

## Preservation and next decision

Production files remain identical to the accepted 6C source. The original 50 paths, archived recovery sources, preferences, encrypted three positive and two negative voice references, MFCC + DTW, manual/widget/tile SOS, SMS formatting, authorization, cooldown, countdown, contacts, GPS/fallback, history, analytics, maps, navigation, Safe Arrivals and existing UI were left alone. No APK installation, app data access, physical maneuver, service activation, emergency event or push. Preserve recovery 7da8f57 lib/features/guardian.dart including Hard Fall Detection, violet personal_injury_outlined, short copy, original switch between Voice and Motion and status item. Keep background services, microphone, wake and locked-screen work for 6E. On later resume invalidate candidates and queued samples before accepting fresh paired data.

**6D.4 + 6D.5 recommendation, pending approval.** Restore only the original settings row and AI Guardian Status with accurate foreground wording, dark mode and enlarged text. Use independent foreground eligibility and preserve Motion ownership of shared hardware. Forward only fresh potential events, never ambiguous/reset states. Recognized shake takes priority. Reserve one source-bound, expiring candidate through the existing central SOS gate before presenting the original audible cancellable sheet. Never queue losing triggers. Recovery ShakeAlert requires armed and automatic consent while the original policy excludes Test Mode from armed. Separate simulation eligibility from live permission, verify cancellation, lock, focus, lifecycle, competing sources and no real dispatch in Test Mode. Keep live impact disabled until separately approved. Retain existing native authorization, recipient recheck, GPS fallback, cooldown, one history ID and confirmed-send analytics. In 6D.6 measure paired timing, real listener cleanup and false alarms with safe ordinary handling. No human falls or drops.

## Complete replay ledger

Target, A and B are counts of potential candidates, with A original and B revised. Match compares B with target. Last outcome is B's most recent diagnostic, not necessarily its final phase. A dash indicates no target or no timed decision. Times are milliseconds from the first marked impact to the first output, so retry rows may span rejected events. Shake is the independent raw control count.

| Group | Trace | Target | A | B | Match | Last outcome | A ms | B ms | Shake |
|---|---|---:|---:|---:|---|---|---:|---:|---:|
| supported | reference turn then quiet | 1 | 1 | 1 | yes | POTENTIAL | 940 | 940 | 0 |
| supported | broad impact | 1 | 1 | 1 | yes | POTENTIAL | 980 | 980 | 0 |
| supported | limited movement | 1 | 1 | 1 | yes | POTENTIAL | 940 | 940 | 0 |
| supported | reposition then settle | 1 | 1 | 1 | yes | POTENTIAL | 2020 | 2020 | 0 |
| supported | after walking | 1 | 1 | 1 | yes | POTENTIAL | 940 | 940 | 0 |
| supported | jittered 16 to 23 ms | 1 | 1 | 1 | yes | POTENTIAL | 940 | 940 | 0 |
| supported | small net turn above gate | 1 | 1 | 1 | yes | POTENTIAL | 940 | 940 | 0 |
| supported | near range high peak | 1 | 1 | 1 | yes | POTENTIAL | 940 | 940 | 0 |
| probe | no low g with turn | 1 | 0 | 0 | miss | NONE | — | — | 0 |
| probe | impact then rest only | 1 | 0 | 0 | miss | NONE | — | — | 0 |
| probe | small turn | 1 | 0 | 0 | miss | INCOMPLETE | — | — | 0 |
| probe | no turn | 1 | 0 | 0 | miss | INCOMPLETE | — | — | 0 |
| probe | turn only after contact | 1 | 1 | 1 | yes | POTENTIAL | 1060 | 1060 | 0 |
| probe | continued movement | 1 | 0 | 0 | miss | EXPIRED | — | — | 0 |
| probe | two separate events inside observation | 2 | 2 | 1 | miss | POTENTIAL | 940 | 940 | 0 |
| probe | two low readings 100 ms apart | 1 | 1 | 0 | miss | INCOMPLETE | 940 | — | 0 |
| ordinary | stationary | 0 | 0 | 0 | yes | NONE | — | — | 0 |
| ordinary | walking | 0 | 0 | 0 | yes | NONE | — | — | 0 |
| ordinary | walking held | 0 | 0 | 0 | yes | NONE | — | — | 0 |
| ordinary | walking pocket | 0 | 0 | 0 | yes | EXPIRED | — | — | 0 |
| ordinary | running | 0 | 0 | 0 | yes | INCOMPLETE | — | — | 0 |
| ordinary | sit | 0 | 0 | 0 | yes | NONE | — | — | 0 |
| ordinary | sit fast | 0 | 0 | 0 | yes | INCOMPLETE | — | — | 0 |
| ordinary | stand | 0 | 0 | 0 | yes | NONE | — | — | 0 |
| ordinary | phone rotation | 0 | 0 | 0 | yes | NONE | — | — | 0 |
| ordinary | table placement | 0 | 0 | 0 | yes | NONE | — | — | 0 |
| ordinary | pickup | 0 | 0 | 0 | yes | NONE | — | — | 0 |
| ordinary | pocket adjustment | 0 | 0 | 0 | yes | NONE | — | — | 0 |
| ordinary | vehicle jolt | 0 | 0 | 0 | yes | NONE | — | — | 0 |
| ordinary | minor bump | 0 | 0 | 0 | yes | EXPIRED | — | — | 0 |
| ordinary | isolated spike | 0 | 0 | 0 | yes | NONE | — | — | 0 |
| ordinary | repeated shake | 0 | 0 | 0 | yes | SHAKE | — | — | 2 |
| ordinary | shake crossing fall Low | 0 | 1 | 0 | yes | SHAKE | 1880 | — | 1 |
| ordinary | shake crossing fall Medium | 0 | 1 | 0 | yes | SHAKE | 1880 | — | 1 |
| ordinary | shake crossing fall High | 0 | 1 | 0 | yes | SHAKE | 1880 | — | 1 |
| open | early off-axis peaks after impact | — | 1 | 0 | open | AMBIGUOUS | 1620 | — | 0 |
| open | rotating phone drop | — | 1 | 1 | open | POTENTIAL | 940 | 940 | 0 |
| open | drop then bounce | — | 1 | 0 | open | AMBIGUOUS | 1040 | — | 0 |
| open | straight drop | — | 0 | 0 | open | INCOMPLETE | — | — | 0 |
| open | short shake below five peaks | — | 1 | 1 | open | POTENTIAL | 1380 | 1380 | 0 |
| open | continued rotation reverses turn | — | 0 | 0 | open | INCOMPLETE | — | — | 0 |
| control | overlap short low inherits deadline | 0 | 1 | 0 | yes | INCOMPLETE | 940 | — | 0 |
| control | long low beyond 550 ms | 0 | 1 | 0 | yes | INCOMPLETE | 940 | — | 0 |
| control | expired impact | 0 | 0 | 0 | yes | EXPIRED | — | — | 0 |
| control | late unrelated rotation | 0 | 1 | 0 | yes | INCOMPLETE | 1780 | — | 0 |
| control | rotation before onset | 0 | 0 | 0 | yes | INCOMPLETE | — | — | 0 |
| control | opposite turns cancel | 0 | 0 | 0 | yes | INCOMPLETE | — | — | 0 |
| control | two separated hits | 0 | 1 | 0 | yes | AMBIGUOUS | 1160 | — | 0 |
| control | duplicate within same episode | 1 | 2 | 1 | yes | POTENTIAL | 940 | 940 | 0 |
| control | independent after recovery | 2 | 2 | 2 | yes | POTENTIAL | 940 | 940 | 0 |
| control | retry after expiry | 1 | 1 | 1 | yes | POTENTIAL | 940 | 940 | 0 |
| control | retry after shake | 1 | 1 | 1 | yes | POTENTIAL | 940 | 940 | 1 |
| control | retry after ambiguity | 1 | 2 | 1 | yes | POTENTIAL | 1080 | 3740 | 0 |
| control | quiet timeout then retry | 1 | 1 | 1 | yes | POTENTIAL | 3900 | 3900 | 0 |
| control | incomplete | 0 | 0 | 0 | yes | EXPIRED | — | — | 0 |
| control | missing gyro | 0 | 0 | 0 | yes | RESET | — | — | 0 |
| control | missing accel | 0 | 0 | 0 | yes | RESET | — | — | 0 |
| control | restart | 0 | 0 | 0 | yes | RESET | — | — | 0 |
| control | cancel | 0 | 0 | 0 | yes | RESET | — | — | 0 |
| control | late gyro | 0 | 0 | 0 | yes | RESET | — | — | 0 |
| control | late accel | 0 | 0 | 0 | yes | RESET | — | — | 0 |
| control | invalid acceleration | 0 | 0 | 0 | yes | RESET | — | — | 1 |
| control | out of range | 0 | 0 | 0 | yes | RESET | — | — | 0 |
| control | gap 121 ms | 0 | 0 | 0 | yes | RESET | — | — | 0 |
| control | duplicate and reversed timestamps | 1 | 1 | 1 | yes | POTENTIAL | 940 | 940 | 0 |
| control | impact delay 550 | 1 | 1 | 1 | yes | POTENTIAL | 940 | 940 | 0 |
| control | impact delay 551 | 0 | 0 | 0 | yes | EXPIRED | — | — | 0 |
| control | low duration 79 | 0 | 0 | 0 | yes | INCOMPLETE | — | — | 0 |
| control | low duration 80 | 1 | 1 | 1 | yes | POTENTIAL | 940 | 940 | 0 |
| control | quiet begins 1500 | 1 | 1 | 1 | yes | POTENTIAL | 2400 | 2400 | 0 |
| control | quiet begins 1520 | 0 | 0 | 0 | yes | EXPIRED | — | — | 0 |
| validation | early turn at 17 ms cadence | 1 | 1 | 1 | yes | POTENTIAL | 1073 | 1073 | 0 |
| validation | late adjustment after settling | 0 | 1 | 0 | yes | INCOMPLETE | 1353 | — | 0 |
| validation | mixed cadence short second low | 0 | 1 | 0 | yes | INCOMPLETE | 940 | — | 0 |
| validation | light walking and placement | 0 | 0 | 0 | yes | NONE | — | — | 0 |
| validation | unequal gyro and acceleration cadence | 1 | 1 | 1 | yes | POTENTIAL | 940 | 940 | 0 |
