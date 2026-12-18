# GuardME Part 3 | Android emergency SMS

**Part 3 core functionality approved, 18 December 2026.** Both phones received the Profile E repeat after one recipient was replaced. See [final acceptance](#o-final-acceptance) for current scope, pending checks and build status. The sections below preserve development history, including superseded map-link formats, debug gates, callback handling and earlier failures. The production message now uses link-free coordinates. GuardME cannot guarantee delivery under every network or device condition.

18 December 2026 · Stage 1 passed per owner. Two earlier multipart attempts failed end to end. Profile A passed with independent recipient confirmation. Profile B failed with Android RESULT_MODEM_ERROR (16). Profile B2 passed with one independently confirmed link-free message. Test Mode restored. Production source updated. Profile D delivered exactly one SMS without mobile data or Wi-Fi. Location timed out.

## A. Initial audit

The working tree started clean. Local main, origin/main and a direct remote lookup agreed on Part 2 commit `9b26b6e`. No AGENTS.md was found. Flutter 3.41.5, Dart 3.11.3, geolocator 14.1.2 and flutter_secure_storage 11.2.0 match the existing project. Android uses Kotlin 2.2.20, AGP 8.11.1, Java 17 bytecode, minimum SDK 24 and compile/target SDK 36. The application ID remains `com.example.guardme`.

Part 2 used a modal coordinator, a three-second simulated handoff timeout, secure contacts and Test Mode. Settings displayed an inert enabled SMS switch. The old communication channel opened a dialer or SMS composer. Only foreground location permissions were declared in the main manifest. No existing automatic SMS sender, consent record or delivery tracking was present. A single handoff timeout could not distinguish an accepted SMS from a failed submission.

## B. Implementation

Manual SOS retains the countdown and concurrent location acquisition. The location budget remains six seconds, fresh threshold 30 seconds, maximum cache age five minutes and maximum uncertainty 5 km. The alert includes manual activation, UTC and device-local time with offset, a static map link when available, accuracy and cache age for cached fixes. Reduced precision or uncertainty of at least 100 m is labeled approximate. The profile is a preview, so no real sender name is available.

## C. Files

Added `lib/services/emergency_sms.dart`, `lib/features/sms_setting.dart`, `android/app/src/main/kotlin/com/example/guardme/EmergencySms.kt`, `test/emergency_sms_test.dart` and this report.

Modified `lib/main.dart`, `lib/features/dashboard.dart`, `lib/features/more.dart`, `lib/features/sos/sos_sheet.dart`, `lib/services/safety_services.dart`, `lib/services/sos_coordinator.dart`, `android/app/src/main/AndroidManifest.xml` and `android/app/src/main/kotlin/com/example/guardme/MainActivity.kt`. No new dependency or backend.

## D. Android architecture

SosCoordinator uses SimulationDispatcher for Test Mode. AndroidSmsDispatcher uses the private Flutter engine channel `guardme/emergency_sms` for checks, explicit setup, individual submissions and bounded result polling. The legacy composer and dialer are outside SOS. Native code accepts no incoming activity intent to send SMS. Kotlin verifies foreground focus, consent and mode flags, event and destination format, message prefix, permission and subscription. The Flutter engine is trusted to read the encrypted settings and validate recipients. Native flags alone do not independently authenticate a compromised engine.

## E. Consent

More → Settings → Automatic Emergency SMS starts off for migrated and new settings. The existing secure JSON preserves contacts and Test Mode. Debug consent is separate from release consent. Authorization and Android permission are independent. A denied or revoked permission blocks submission even if the preference is on. Enabling does not activate SOS. Test Mode defaults on and overrides consent. Turning off both settings still permits alert preparation.

## F. Permission and distribution

Only SEND_SMS was added. [Android permission reference](https://developer.android.com/reference/android/Manifest.permission#SEND_SMS) describes the dangerous, hard-restricted permission and installer allowlisting. A system denial without a rationale after a request may indicate permanent denial or installer restrictions. The app cannot reliably distinguish those causes. No permission bypass, default SMS role, phone-state permission, SMS inbox access or background service is used. [Google Play policy](https://support.google.com/googleplay/android-developer/answer/10208820) lists physical safety alerts as a possible exception. A thesis debug installation does not establish Play eligibility. Production would require a qualifying core use, declaration, review, disclosure and appropriate privacy practices.

## G. SIM selection

[SubscriptionManager](https://developer.android.com/reference/android/telephony/SubscriptionManager#getDefaultSmsSubscriptionId()) supplies the Android SMS default. Configure that default in Android settings. No slot fallback or automatic alternate SIM retry. A missing default, airplane mode, unavailable SIM or detected mid-event change blocks sending. [SmsManager](https://developer.android.com/reference/android/telephony/SmsManager) is bound to that subscription using createForSubscriptionId from API 31 and getSmsManagerForSubscriptionId below it. SIM readiness cannot guarantee coverage, balance or SMS provisioning.

## H. Status

Method return starts tracking. Sent requires a positive Android sent callback for every segment. Delivery requires a matching 3GPP status report with successful destination receipt for every segment. Unsupported formats, missing reports and late callbacks leave delivery unconfirmed. Polling runs for up to 60 rounds at 750 ms intervals with a 60-second elapsed guard and bounded channel waits. Missing sent callbacks become unknown. There is no read receipt or guarantee of assistance.

## I. Multipart and recipients

The dispatcher re-reads selected, valid contacts and compares IDs and normalized numbers before each separate submission. Legacy duplicates remain excluded. Android divideMessage handles encoding and segmentation. Each recipient has a unique attempt key and separate segment states. The result distinguishes partial transmission, unknown and failure. Unicode and longer messages can increase charges per recipient. The OS or carrier may retain messages independently of GuardME.

## J. Cancellation and duplicate prevention

The home modal guard, single-use coordinator, dispatcher guard and process-local native event/recipient and destination checks prevent repeated attempts. The app treats channel submission as potentially irreversible. Cancellation or minimization during preparation prevents sending. After handoff it stops subsequent submissions where possible and cannot retract prior requests. Explicit non-exported receiver callbacks use random attempt IDs, segment indexes and separate sent and delivery intents. Sent intents are immutable and one-shot. Delivery intents accept carrier report data. Segment state expires after two minutes. No durable queue, SMS body, location or recipient ledger is written. Restart cannot replay an event. A lost process loses results and the in-memory duplicate guard. A new manual activation is a new incident and may repeat a prior alert. No automatic retries or exactly-once carrier guarantee.

## K. Automated verification

Flutter analyze --no-pub reported no issues. Flutter test --no-pub --concurrency=1 --reporter expanded passed 52/52 after correcting the test harness. All 27 existing tests remain unchanged. The 25 additions cover secure settings, initial mode gates, permission and service failures, recipient removal, duplicate attempts, changes between recipients, mock single and multipart results, contradictory callbacks, timeouts, interruption and restart without replay. Tests exercise the Flutter channel contract. Kotlin telephony, OS callbacks and actual process death were not independently unit-tested.

## L. Android build and install

flutter build apk --debug --no-pub succeeded. Installed build/app/outputs/flutter-apk/app-debug.apk with adb -d install -r. Android retained the original installation timestamp and reported a successful cold launch. SEND_SMS was ungranted with RESTRICTION_INSTALLER_EXEMPT. This does not guarantee that a runtime grant will succeed.

## M. Physical device

ADB identified the existing package on an Android 12 device with telephony, one loaded SIM, one absent SIM, a configured SMS default and airplane mode off. The home screen showed simulation and two selected trusted contacts after upgrade. Back during the countdown returned to the simulation dashboard. A second simulated event completed with two eligible contacts and “Test completed. No SMS sent.” Settings showed Automatic Emergency SMS off, Test Mode overriding SMS, permission required and default SMS SIM ready with coverage unconfirmed. No live SOS was initiated. No permission was granted via ADB. The phone was left on Settings.

## N. Remaining checks

The owner confirmed that all manual Stage 1 acceptance checks passed. This includes the authorization flow, permission denial and grant, preference persistence, retained contacts, disabled behavior and repeated activation. These are owner-reported results.

### Stage 2 preparation

The installed APK matched the tested debug APK by SHA-256. The active Android user had SEND_SMS and precise location permission. Location was enabled. GuardME showed authorization on, Test Mode on, and default SMS SIM ready. Android reported default SMS subscription ID 1, one loaded SIM, one absent slot, airplane mode off and one voice registration in service. The initial dashboard showed two eligible contacts. The owner elected to narrow selection manually. No saved contacts were edited by the assistant.

Source inspection confirmed the debug prefix and removal of the emergency plea before handoff to the same Kotlin SmsManager submission path. The native debug guard rejects missing test prefixes. The owner selected one consenting recipient. Home showed exactly one eligible contact and the live SMS warning before the actual attempt. The earlier simulation screen and preliminary responses were excluded after the owner clarified that no activation had yet occurred.

### Stage 2 initial live attempt — partial transmission, no confirmed receipt

| Check | Evidence and outcome |
| --- | --- |
| Manual activation | Owner initiated one live SOS. No ADB or scripted activation. Owner reported the post-countdown screen. The three-second duration was not independently timed on this attempt. |
| Preparation | Owner reported one eligible contact and a recent precise fix, two seconds old with approximately 14 m reported accuracy. The outgoing draft was designed to include real location. No coordinates retained here. |
| Submission | Android AppOps recorded SEND_SMS use after activation. Default SMS subscription ID 1 was verified before activation. |
| Sent callbacks | GuardME showed partial transmission, two of three parts sent and transmission failure. The owner and assistant both observed this. Zero of one contacts had all parts confirmed sent. |
| Delivery callbacks | No complete delivery confirmation. Individual delivery report data was not established. |
| Receiving handset | Owner independently checked and reported no new message at the time of checking. Header, link, contents and arrival could not be verified. No visible duplicates were reported. A single observation cannot establish duplicate prevention or rule out later arrival. |
| Recovery | No resend, no additional test. Test Mode switched back on and verified by checked switch and Home simulation banner. One selected contact remains. Consent and Android permission unchanged. |

The sender correctly distinguished incomplete segment transmission from complete success. The native adapter groups several Android failure codes under a generic failure, so the precise cause and affected segment cannot be established from the observed UI. A missing segment may prevent multipart reassembly. The evidence does not identify the carrier, device or app as the cause. Charges may still apply. Before another attempt, preserve privacy-safe Android result codes and segment indexes for diagnosis and verify with mocks. No new code or APK was deployed during this test.

### Stage 2 second live attempt — partial transmission repeated

The owner reported adding TNT prepaid load, enabling mobile data and successfully sending a regular message to the receiving phone. The protocol of that separate message was not independently verified. The owner authorized one further manual GuardME test with the same consenting participant.

- **Preflight.** The active Android user had SMS permission. One SIM was loaded, voice service was registered, airplane mode was off and default SMS subscription ID 1 was unchanged. GuardME showed the live SMS warning and exactly one eligible contact.
- **Physical verification.** After the owner's manual activation, Android AppOps showed a new SEND_SMS operation. Both the owner and assistant saw partial transmission, two of three parts sent, zero of one contacts fully sent and one eligible contact. Countdown duration was not independently timed.
- **Receiving handset.** The owner reported no new GuardME message. Complete delivery, received content, link accuracy and duplicate prevention remain unverified.
- **Diagnosis.** The result persisted after adding load. The balance alone does not explain the repeated failure on this evidence. A filtered radio diagnostic check yielded no specific failure code. The two attempts have the same aggregate count, which does not identify whether the same segment failed. No new automated tests, code changes or installations were made for this retest.
- **Safety.** No automatic retry. Test Mode was restored and verified by the checked switch and simulation banner. One contact remains selected.

Further live testing is paused. A new attempt requires fresh approval and manual activation. Confirm a complete single-recipient message independently before moving to multiple recipients, cellular-only operation, service loss, revocation during live operation, minimization, map accuracy, duplicates and physical dual-SIM checks.

## Part 3.1 | SMS failure diagnostics

This section supersedes the original message format and callback implementation above. The two historical tests used the previous APK. No earlier result code can be recovered from the aggregate count.

### Audit conclusions

- In the old receiver only an explicit non-OK sent callback outside its radio-off and no-service cases produced the generic failure label observed both times. A missing callback stayed waiting until timeout, then became unknown. The evidence supports two Android sent successes and one Android-reported failure per incident. It cannot establish which segment failed, whether any reached the handset individually or the underlying cause.
- Unique attempt UUIDs, segment indexes and callback kinds were already in the intent data URI. No evidence of colliding identities, reversed order or an aggregation error was found. Android used one multipart submission. The old sent intent was immutable, so the platform's fill-in extras could be lost. Kotlin also discarded the raw code. These explain missing diagnostic detail. They do not establish the cause of the failed transmission.
- The owner checked that the earlier successful TNT comparison was an SMS to the same consenting recipient. This is owner-reported evidence. It does not verify multipart handling. Carrier filtering, modem behavior, balance and content-related failures remain unconfirmed. Avoid attributing blame until the new diagnostics supply evidence.

### Implementation and privacy

The new Android file `SmsDiagnostics.kt` supports `EmergencySms.kt`. A per-attempt UUID links event ID, internal recipient ID, subscription ID, part count and encoding estimate to zero-based native indexes shown as one-based segment numbers. Each callback records result value and Android constant when recognized, optional radio errorCode, UTC wall time and monotonic elapsed milliseconds. Delivery records include decoded 3GPP TP-Status when available. Delivery confirmation requires a successful sent callback and a destination receipt. Unrecognized reports stay unconfirmed. Duplicate sent callbacks are ignored. Delivery may arrive before sent. Temporary delivery reports can progress to final status.

Explicit receiver intents use a fixed component, action and unique URI. The manifest receiver remains non-exported. Both kinds permit Android fill-in extras, with explicit mutable flags from API 31 and one-shot sent intents. Temporary report handling requires reusable delivery intents. Pending tokens are cancelled and in-memory records removed after two minutes. No SMS body, coordinates, phone numbers or raw PDUs are logged or added to diagnostic records. Inspect **SMS diagnostics** before closing the result sheet. Missing callbacks remain unconfirmed or unknown. No automatic resubmission.

The Android references describe [PendingIntent mutability and identity](https://developer.android.com/reference/android/app/PendingIntent) and the optional radio errorCode in [SmsManager](https://developer.android.com/reference/android/telephony/SmsManager). The code checks that divideMessage parts concatenate exactly to the original in order, checks both callback list lengths and routes once to sendTextMessage or sendMultipartTextMessage. A default subscription change blocks submission. No extra permission or SMS dependency was added.

### Templates and gates

The production wire template uses a local timestamp with UTC offset, manual trigger, assistance request, recent or cached label, age for cache, ASCII +/- and approximation warning, and a static map URL or explicit unavailable location. The prior em dash, plus-minus and redundant second timestamp are absent from the wire format. The historical simulation preview stays available. The prior three-part count alone cannot prove the precise encoding used on those attempts.

The debug build accepts only the exact single-part Profile A text, **GUARDME TEST - NO EMERGENCY. Basic SMS test.** The live coordinator requires one eligible contact and skips location acquisition for A. Existing Test Mode, consent, permission and subscription controls remain active. Profile B is a compact location template. C repeats labeled numbered test blocks for multipart coverage. B and C are prepared for offline verification only in this build. No actual location may be used for B without approval. C must wait for successful A and B.

### Verification and next approval

Flutter analysis passed with no issues. The sequential Flutter suite passed 55/55. All 52 prior test cases remain. The existing channel mock now returns indexed records and the debug handoff assertion checks the new exact Profile A body. Three added cases exercise compact GSM-compatible content, explicit error versus missing callback with privacy assertions, and a multi-contact block for Profile A. The first run caught a simulated location feedback regression which was corrected before the passing run. Existing countdown, cancellation, isolation, duplicate suppression and lifecycle tests passed.

The incremental debug APK built and installed with adb install -r. The original installation timestamp was preserved. The phone reported TNT, one loaded SIM, default subscription ID 1, SMS authorization and permission granted, SIM ready, one eligible contact and Test Mode on. Android AppOps showed only the prior operation before and after the checks. No live SMS was sent for Part 3.1.

The Settings no-send probe exercised real divideMessage, order and count checks, distinct PendingIntent tokens on the phone and single versus multipart branch selection with inert actions. Synthetic callback checks exercised waiting, delivery before sent, contradictory duplicates and an explicit failure with a synthetic radio extra. The probe did not exercise real network submission, radio callbacks or delivery. No real error code was available. Encoding is Android's calculateLength estimate and segment counts are from divideMessage on this subscription.

| Offline input | Encoding | Parts |
| --- | --- | --- |
| A basic | 7-bit | 1 |
| B synthetic static link | 7-bit | 1 |
| C numbered multipart | 7-bit | 2 |
| Compact production sample with synthetic location | 7-bit | 1 |
| 79 ASCII letters and one em dash | 16-bit | 2 |

Different coordinates, cache age and approximation text may change the production count.

### Profile A live verification — passed on 18 December 2026

The owner authorized one manual activation and confirmed the same consenting participant. The installed APK hash matched the tested build. Preflight verified SMS permission, authorization, TNT default subscription 1, service, the live Profile A warning and one eligible contact. The owner activated SOS. Countdown duration was not independently timed.

| Evidence | Observed result |
| --- | --- |
| Android operation and GuardME status | New SEND_SMS operation. One of one contacts sent. Delivery confirmed. |
| Diagnostic details read from the handset | Subscription 1, 7-bit, one segment, segment 1/1 delivered |
| Sent callback | RESULT_OK (-1), 963 ms after attempt creation |
| Delivery callback | RESULT_OK (-1), TP-Status 0, 7,271 ms after attempt creation |
| Independent handset check | Owner confirmed receipt of the exact Profile A basic test text on the receiving phone. No location, link or timestamp was included. |
| Recovery | No retry. Test Mode restored and verified by both switch and simulation banner. One contact remains selected. |

This verifies one plain single-segment SMS on this configuration. No duplicate was reported. A separate count of received copies was not confirmed. Prior multipart failures remain unexplained. Profile B is the next candidate and requires a separately approved build and test with explicit location consent. Profile C remains pending successful B. Neither was transmitted.

### Profile B — controlled location SMS

The owner authorized one manual location test with the same consenting recipient and TNT subscription as A. The new debug APK supersedes the A-only build. The test subscription ID is supplied at build time via GUARDME_TEST_SUB. A missing or different subscription blocks the attempt. The native layer also verifies the active default before sending. No contact or coordinates are compiled into the test.

The coordinator requires one eligible contact. The dispatcher refreshes the device fix immediately before formatting, rejects a missing or unusable location and includes fresh or cached status, age in seconds, accuracy in metres, an approximation warning when applicable and coordinates in a static Google Maps URL. The device location provider can combine GPS and other signals. Satellite-only origin is not independently established.

The native gate accepts only the Profile B test format and requires a 7-bit encoding estimate plus exactly one divideMessage part matching the complete text. The same SmsManager dispatcher handles submission. A one-use flag is committed before the send call so process recreation or an uncertain outcome cannot authorize another Profile B attempt. The dispatcher requests Test Mode restoration immediately after handoff while continuing to observe the existing attempt.

Flutter analysis passed. All 58 sequential mock-based tests passed, including missing location, changed subscription and long cached location text. No automated test transmitted a message.

#### Profile B physical results — failed

The incremental APK installed in place and retained the original installation timestamp. The owner confirmed the same consenting recipient as A. Before manual activation, Home showed one eligible contact and the Profile B location warning. TNT was the sole loaded SIM with default subscription 1. SMS permission, precise location permission and location services were enabled.

| Evidence | Result |
| --- | --- |
| Device location | Recent fix, 2 seconds old at preparation, reported accuracy ±20 m. The message included the coordinates in the static Google Maps URL. No private coordinates or URL are recorded here. |
| Native validation | The offline sample and actual attempted message both measured 7-bit and one segment. The complete actual body passed the native format, divideMessage count and content checks before sendTextMessage. |
| Android sent callback | Segment 1/1 failed. RESULT_MODEM_ERROR (16) at +784 ms. No additional radio errorCode was displayed. Android recorded a new SMS operation. |
| Delivery | No delivery callback observed before the failed attempt ended. No delivery time available. GuardME showed zero of one parts sent and zero of one recipients sent. |
| Independent receiving handset | The owner checked and confirmed no new Profile B message. Map opening and pin accuracy could not be verified. |
| Safety | One manual attempt, no retry. Automatic Test Mode restoration verified by the Home simulation banner. No live Profile C or Part 4 work. |

#### Comparison and limitations

Profile A was short plain text, one 7-bit segment, sent at +963 ms with delivery at +7,271 ms. Profile B was longer and added location metadata and a URL, still within one 7-bit segment. Both used the same TNT subscription and consenting recipient. B demonstrates that a failure can occur without multipart transmission or Unicode encoding. It does not establish that URL filtering, content length, device hardware or the carrier caused the error. The historical multipart failures cannot be assigned this code retrospectively. Android's [SmsManager result reference](https://developer.android.com/reference/android/telephony/SmsManager#RESULT_MODEM_ERROR) identifies the modem result. The exact network cause remains unknown.

Do not advance to Profile C. A future diagnostic comparison could isolate content by using similar-length plain text without a URL, subject to separate approval. No further transmission is authorized.

### Profile B2 | Link-free GPS diagnostic

#### Initial audit

The old Profile B template and compact production body used mapLink. The legacy emergencyMessage draft also constructed a Maps URL directly. SafetyCommunication accepted a caller-provided composer body but did not generate links. There were no links in A or the numbered multipart sample. The original callback receiver recorded per-part outcomes and encoding, but did not expose the encoding-unit count.

The B2 build replaces the active debug location message and simulation preview. It retains SosCoordinator, the three-second countdown, SafetyLocation, secure settings, the trusted contact selection, AndroidSmsDispatcher and the existing native sender. At preflight the release path still used its prior template. The adoption section below supersedes that behavior. Do not distribute this diagnostic build as a completed emergency solution.

#### Philippine SMS filtering

[Globe's customer FAQ](https://www.globe.com.ph/help/why-globe-blocks-texts-with-clickable-links) documents filtering of person-to-person texts with clickable links, including texts from known senders. [Globe's October 2023 account](https://www.globe.com.ph/about-us/newsroom/corporate/globe-lauds-ntc-memo-requiring-telcos-to-block-sms-with-clickable-links) describes the revised NTC memorandum dated 27 September 2023 covering clickable domains, URLs, shortened links, Smart Links and QR codes. This is the operator's account of the directive. [ABS-CBN News](https://www.abs-cbn.com/business/2024/8/6/pldt-smart-warn-of-unclickable-links-sent-by-scammers-1013) reports PLDT and Smart's anti-scam warnings.

URL filtering is plausible. The Globe policy does not identify how TNT handled this particular SMS. Android [SmsManager](https://developer.android.com/reference/android/telephony/SmsManager#RESULT_MODEM_ERROR) identifies code 16 as a modem error without naming a filtering rule. Profile A succeeded, B failed with code 16, and the two earlier multipart failures lack raw codes. Even a B2 success would not isolate the effect of the URL because body length, wording, time and network conditions can differ. B2 sends ordinary location information without links or substitutes for links.

#### Message and safety policy

The test begins with `GUARDME TEST - NO EMERGENCY.` The adopted production opening is exactly `GUARDME SOS! I might in danger right now. Need help. Contact me now.` The new link_free_sms.dart formatter uses signed decimal degrees, latitude first, explicit Latitude and Longitude labels, range checks, decimal points and six places. Precision of display does not improve measured accuracy. Accuracy is rounded up in metres. Last-known data carries age in seconds. Reduced precision or uncertainty of at least 100 m receives an approximation label. Missing location produces an explicit unavailable draft and blocks a live B2 location test. The activation timestamp uses device-local day, English month, 24-hour time and PHT at UTC+8, otherwise a numeric UTC offset.

The formatter starts with single line breaks, shortens supporting labels, then compacts status and timestamp while retaining essential fields. Its length budget is only a heuristic. Android calculateLength reports encoding and units. The authoritative divideMessage check requires an exact round trip and a single 7-bit segment for live B2. Native format validation restricts the test to the GPS text grammar and valid ranges. There is a separate persistent one-use B2 guard. The existing debug mode restores Test Mode after handoff. No automatic retry is scheduled. For production, if necessary information still requires multiple segments, retain the complete text and route through sendMultipartTextMessage with individual part reports. Multipart reliability remains unverified.

#### B2 verification before live authorization

All 64 sequential Flutter tests passed. The 58 existing cases remain, with the B and simulated preview expectations updated for B2. Six additional cases cover the requested opening, unavailable fallback, coordinate boundaries and signs, timestamp, absence of links, uncertainty and worst-case compaction. Analysis passed after removing redundant interpolation braces. The installed debug APK preceded that syntax-only cleanup. The debug build succeeded with GUARDME_TEST_SUB set to the same subscription as A and B.

The in-place USB update preserved the installation timestamp and both contact cards. Home showed one eligible recipient. Contacts showed one selected card with matching prior initials and one excluded card. Full recipient identity and consent should be confirmed by the owner before manual activation. Settings showed authorization retained, Test Mode overriding SMS, Android SMS permission granted and default SIM ready. The phone reported TNT subscription 1 and precise location permission. No new Android SMS operation occurred.

| Native offline measurement with synthetic inputs | Android encoding | Units | divideMessage parts |
| --- | --- | ---: | ---: |
| Basic A | 7-bit | 44 | 1 |
| Link-free B2 | 7-bit | 115 | 1 |
| Link-free production candidate | 7-bit | 155 | 1 |

These are synthetic counts. The actual B2 message was measured separately below.

#### B2 live verification — passed, 18 December 2026

The owner authorized and manually activated one test for the same consenting participant. The installed debug APK matched the tested build by SHA-256. Preflight verified one recipient, the B2 warning, TNT subscription 1 in service, SMS permission and precise location access. No additional live attempt was made.

| Check | Evidence |
| --- | --- |
| Actual message | Test header, explicitly labeled decimal latitude and longitude, fresh fix, accuracy and activation timestamp. No domain or hyperlink. Coordinates and contact details omitted for privacy. |
| Device fix | Recent fix aged 2 seconds at preparation, reported accuracy 20 m. Activation timestamp 18 Dec 12:54 PHT. |
| Native segmentation | Subscription 1, 7-bit, 119 encoding units, exactly one segment. Native divideMessage validated the complete text before sendTextMessage. |
| Sent callback | Segment 1/1, RESULT_OK (-1) at +908 ms. No error reported. |
| Delivery callback | RESULT_OK (-1), TP-Status 0 at +6,847 ms. GuardME showed one of one contacts sent and delivery confirmed. |
| Independent receipt | The owner verified exactly one received copy on the other handset. The labeled coordinates and timestamp matched the sender preview. This verifies faithful transmission. Physical location accuracy was not independently measured. |
| Recovery | No automatic retry. The automatic Test Mode reset was verified on Home by the simulation banner. One eligible contact remains. |

#### Production adoption

After independent confirmation, emergencyMessage was switched to the link-free formatter for fresh, approximate, last-known and unavailable locations. The production payload, preview and dispatcher now share one prepared message. Kotlin requires the exact opening and plain GPS text. The former URL builder was removed. Debug B2 remains explicitly marked as a test with its one-use guard. No actual emergency wording was transmitted. The phone remains on the verified B2 test installation.

B2 succeeded where B failed. The contrast is consistent with URL filtering but does not prove causation. B's unit count was not recorded and the tests also differed in wording, timing and network conditions. A single successful B2 event does not establish a general reliability rate. The prior multipart failures remain unresolved.

#### Post-adoption verification

Flutter analysis reported no issues. All 65 tests passed sequentially with mock SMS submission. The default production builder was checked against the exact opening, negative coordinates, cached and approximate fixes, unavailable fallback and link-free formatting. The incremental Android debug APK compiled successfully. No release APK was deployed or live-tested. The successful handset result above applies to B2, not to transmission of the longer production alert.

## Profile D | Semi-offline verification preparation

### Scope and installation

The previously verified post-adoption debug APK (SHA-256 prefix `a46595219297`) was installed in place first. The installed hash matched, the original installation date was retained and Home showed simulation with one eligible recipient. That build still enforced its consumed B2 lifetime test flag and lacked separate location and workflow timing. Profile D therefore required an incremental diagnostic build. No application storage was cleared. The package remains `com.example.guardme`.

### Duplicate investigation and 30-second gap

The old B2 native guard stored a permanent used flag after the approved B2 handoff. An additional live activation could receive the same “duplicate” status as an actual replay. The debug dispatcher restored Test Mode after the native call returned. It did not toggle the mode before that submission. Simulation does not call the native sender or use up a live attempt.

The shared Android submission path now enforces a 30-second interval between distinct live events, starting immediately before the first irreversible submission. It uses elapsed realtime and a private last-event ID, boot counter and timestamps to survive process recreation. A reboot uses elapsed uptime and the recorded wall time. The gate does not store destinations or locations. A later failure or unknown result still consumes the interval. Other eligible recipients of the same event are allowed through the interval check. Duplicate recipient or destination attempts remain blocked. Simulation, cancellation during preparation and validation failures before submission do not start the interval. A blocked event is never queued or automatically retried. A fresh activation is required.

In the diagnostic build, switching Test Mode off explicitly enables one controlled attempt. Native code consumes that allowance before the send call. GuardME restores Test Mode after handoff while monitoring that attempt. This diagnostic reset does not change the production preference. The permanent B2 flag is no longer consulted for D. A later separately approved diagnostic can be enabled again without reinstalling. Future triggers must use this same event and native submission path to inherit the interval. No sensor or voice trigger was implemented.

### Conditions and measurement plan

The owner confirmed the same consenting recipient and configured the sending phone. ADB reported Wi-Fi disabled, mobile data disabled globally and for the selected subscription, no active default data network, airplane mode off, location enabled, one TNT SIM loaded, default SMS subscription 1 and cellular voice registration in service. These are preflight conditions, not proof of SMS service or delivery. The app does not gate SMS on internet access. Cellular registration and a usable SMS plan or balance remain necessary.

The diagnostic uses the link-free production formatter with the test opening `GUARDME TEST - NO EMERGENCY.` Location lookup runs concurrently with the three-second countdown. A valid fresh or labeled last-known fix includes coordinates and accuracy. The explicit unavailable fallback is permitted for D. Native validation rejects a production opening or more than one 7-bit segment. Android divideMessage checks the actual body before transmission.

Location lookup time runs from the provider request to its result, including fallback. It is not fix age. Activation-to-submission measures time to the platform handoff. Workflow total runs from SOS activation through the terminal coordinator state, including callback polling or timeout. Native sent and delivery durations start at native attempt creation. The overlapping durations should not be added. Independent receipt must be verified separately.

### Profile D verification before authorization

The corrected debug APK was installed in place and its hash matched the local build (SHA-256 prefix `70d2b0652e6f`). The installation date was preserved. Home showed one selected trusted contact. Settings showed authorization retained, SMS permission granted, Test Mode on and the default SMS SIM ready. Precise location permission was granted. The location service was initially on and was observed off during a later check. Permission alone does not enable the service.

Flutter analysis found no issues and 67/67 sequential tests passed. Mock coverage includes simulation followed by a new manual live event, the order of Test Mode restoration, no delayed retry after a blocked event, eligibility of a fresh event after the interval, location-unavailable handling, cancellation, changed subscription and separate timing fields. The installed native no-send check validated the interval at 0, 29,999 and 30,000 ms and allowed a different recipient under the same event gate. This is logic verification, not a series of live transmissions.

| Android offline sample | Encoding | Units | divideMessage parts |
| --- | --- | ---: | ---: |
| D with synthetic fix | 7-bit | 115 | 1 |
| D with location unavailable | 7-bit | 72 | 1 |
| Complete production SOS with synthetic fix | 7-bit | 155 | 1 |

The production check validated the exact opening, labeled coordinate line and link-free text. These counts do not predict every possible actual payload. No SOS was activated during preparation. Android showed no new SEND_SMS operation.

Final preflight after the owner restored Location confirmed location mode 3, Wi-Fi and mobile data off, no default internet network, airplane mode off and TNT subscription 1 in service. Both encrypted contact records were accessible in the UI. One was selected and one excluded. The owner confirmed the selected contact is the previous consenting participant. GuardME returned to Home with Test Mode on.

### Profile D live result — cellular SMS and fallback passed, offline coordinates unverified

On 18 December 2026 the owner authorized and manually activated exactly one Profile D test at 14:57 PHT. The 30-second gap was clear before enabling live mode. There was no previous D cooldown record and the last Android SEND_SMS operation was over two hours earlier. The owner confirmed the same consenting recipient and Home showed exactly one eligible contact. Before and after activation, Android reported Wi-Fi and mobile data off, no active default internet network, airplane mode off, location enabled, TNT subscription 1 selected and cellular service in range. Precise location permission was granted.

| Field | Verified result |
| --- | --- |
| Countdown | 3,003 ms |
| Location lookup | 6,027 ms to timeout. No usable fix or cached fallback at the deadline. Age and accuracy unavailable. |
| Activation to platform submission | 6,064 ms |
| Actual SMS | 7-bit, 73 encoding units, exactly one segment, TNT subscription 1 |
| Native sent callback | RESULT_OK (-1) at +1,013 ms from native attempt creation |
| Native delivery callback | RESULT_OK (-1), TP-Status 0 at +6,530 ms from native attempt creation |
| Total workflow | 13,119 ms from activation to terminal app status, including callback polling |
| Independent confirmation | Owner checked the receiving handset and confirmed exactly one matching copy. No duplicates observed. |
| Recovery | Home simulation banner verified. No automatic retry or additional live transmission. |

The message was labeled `GUARDME TEST - NO EMERGENCY.`, followed by `GPS: Location unavailable.` and `18 Dec 14:57 PHT.` It contained no URL. Coordinate labels, freshness and accuracy were inapplicable because no position was available. The actual count differs from the synthetic unavailable sample because the live timestamp has a two-digit day.

GuardME explicitly reported “Location lookup timed out.” The six-second deadline runs concurrently with the countdown. The app accepts a fresh position up to 30 seconds old or a valid last-known position up to five minutes old with positive reported uncertainty no greater than 5 km. No qualifying position was available at timeout. The diagnostics do not distinguish delayed satellite acquisition, unavailable recent cache, or rejected readings. Location had previously been toggled off and back on. That may have affected cache availability. The evidence does not show that internet access is required for GPS. No location thresholds were changed.

For the thesis, this test demonstrates one successful native SMS transmission and independent receipt without Wi-Fi or mobile internet on the sending phone, using cellular SMS service. It demonstrates graceful location-unavailable behavior. It does not establish fresh or cached coordinate transmission under those conditions, complete network independence or a general reliability rate. The successful GPS-bearing B2 test was a different trial. The next useful investigation would be a separately authorized location-only diagnostic without sending another SMS.

## N2. Profile D2 — foreground location fallback and retention

### Starting point

Before D2, SafetyLocation started a high-accuracy geolocator stream and requested Android's last-known position during the three-second manual countdown. It could also retain an older stream candidate for the current request. No GuardME GPS record survived a restart. Age used the position timestamp. Profile D ran out of its six-second budget at 6,027 ms without an eligible candidate. The result cannot distinguish an empty OS cache, rejected candidates or a late fix. It does not establish that disabling internet caused the timeout.

SafetySettings and SafetyStorage already stored contacts and preferences through Flutter Secure Storage. D2 adds a separate encrypted key using that same backend. No new permission, package, server or background collection. Android coarse and fine location remain foreground permissions. SMS authorization and SEND_SMS are independent.

### Storage inventory

Sizes are approximate. File sizes below are pre-D2 observations on the debug phone, not additive per-field estimates. Encryption refers to the app layer. Android sandboxing alone is not counted as encryption.

| Data and mechanism | Encryption and restart | Scale and growth | Lifetime and removal |
|---|---|---|---|
| Contact IDs, names, normalized numbers and selection in safety_settings_v1 | Encrypted values, persistent | Shared secure XML 578 B before D2. Roughly 100–400 B per ordinary contact before encryption. List grows with user additions. | User edits or removes contacts. No expiry. |
| Test Mode, build-specific SMS authorization, D2 opt-in and retention in the same document | Encrypted, persistent | Tens to hundreds of bytes, fixed fields | Remain until changed. Controlled debug SMS can restore Test Mode for safety. Cache cleanup never clears consent or contacts. |
| D2 last_known_location_v1 in secure storage | Encrypted, persistent across app restart | One record, roughly 200–350 B JSON plus encryption and XML overhead. No history. | Newest valid fix replaces prior value. Delete Saved Location removes just this key. Disabling deletes and blocks saving. See expiration below. |
| Secure storage key wrapping and configuration | Android key protection and wrapped key material. Configuration and XML metadata not assumed encrypted. Persistent. | 536 B and 240 B, fixed setup overhead | Managed by storage plugin and Android. No routine purge. App data removal or uninstall resets local storage. |
| Native sms_setup preferences including permission prompt state, diagnostic arm and prior profile flags, last random event ID, wall/elapsed/boot cooldown markers | Private XML, no app encryption, persistent | 478 B, fixed keys, most recent cooldown only | Updated by setup and manual dispatch. Cooldown expires logically after 30 s. No per-item purge UI. No queued SMS. |
| Android permission grants, default SMS subscription, system location cache and possible system SMS records | OS or provider controlled, encryption and persistence vary | External to GuardME, sizes and growth unknown | Android settings, messaging app and provider policies. Deleting the app fix does not clear Android's cache or messages already delivered. |
| UI navigation, contact drafts, loaded settings, position candidates, SOS payload, preview, timing and outcomes | Process RAM only, no app encryption, no restart recovery | Typically KB per workflow plus contacts and segments | Cancel timers and stream on completion or cancellation. Release references when finished or result sheet closes. Keep open results for review. No restored message or automatic retry. |
| Native callback tokens, status and replay protection | Process RAM, no app encryption, no restart recovery | Small per segment. Consumed event/recipient keys and destination fingerprints can grow with attempts during a process lifetime. | Pending attempt cleanup at most 120 s under normal scheduling. Keep replay guards until process exit. Persistent cooldown above is independent. |
| Debug runtime assets and caches | App-private files, no app encryption, can survive restart | app_flutter about 80,183 KiB including debug kernel and snapshots, profile marker 24 B, cache 4 KiB and code_cache 21 KiB. Runtime sizes vary. | Flutter/Android manage regeneration and eviction. No app history in these files identified. No app database found. |
| Diagnostic measurements and simulated preview | Page RAM only, no restart recovery | Four windows and one preview, bounded | Cleared on new action, backgrounding or disposal. No persistent diagnostic log introduced. |

No ordinary logging of message bodies, phone numbers or coordinates is needed. If persistent diagnostics are ever justified, redact at source, expire after seven days and rotate at a fixed total size such as 1 MiB. Existing backup exclusions protect app preferences. Logical deletion is not a guarantee of forensic erasure.

### Policy and implementation

- Saving defaults off, including migration. Settings requires affirmative consent. Refresh Location, an authorized manual SOS and foreground diagnostic requests can save a valid result. Launch and resume check retention only. No periodic tracking.
- One versioned record holds latitude, longitude, original acquisition time, horizontal accuracy, permission precision, provider path and a clock anchor. Reject mocked, invalid, future and over-5,000 m error positions. Serialize access, prevent older writes and use better accuracy to break timestamp ties. Manual deletion invalidates pending saves.
- Age starts at acquisition, never at read or write. Geolocator exposes a wall timestamp here. Anchor age at save against Android elapsedRealtime and boot count. Reject uncertain saved ages on reboot, elapsed rollback or clock disagreement over two seconds. Clock changes before first observation cannot be fully reconstructed.
- Fresh stream limit 30 s. Compare the newest eligible Android, stream and GuardME candidates up to five minutes old. Saved positions are always labeled last known with age. Recheck access and age before use. Revocation or precision downgrade prevents reuse of a previously precise record. No eligible position still permits a location-unavailable alert.
- Default retention 30 minutes, selectable 5, 10, 15 or 30. At the retention boundary the record expires. Check on launch, resume, storage access and while Settings is displayed. Physical deletion can wait until next access when suspended or closed. No deletion service. Five-to-thirty-minute fallback remains disabled. A commuter could be far from that position, misdirecting help. Enabling it would require separate approval and an explicit outdated label with age.
- The link-free formatter retains the requested production opening, labeled coordinates, accuracy and local activation timestamp. Native SmsManager.divideMessage remains the final segmentation check on actual submission. Location-only diagnostics do not submit or verify carrier delivery.
- Future sensor policy only. Use bounded volatile motion buffers, process audio locally where practical, never persist raw ambient speech, release resources when disabled and discard detection metadata at session end unless a separate minimum retention policy is approved.

### Verification on 18 December 2026

**Automated.** Flutter analysis reported no issues. The complete sequential Flutter suite passed 89/89, comprising 67 existing and 22 new tests. The first run stalled at the transition to widget tests. Releasing the completed storage queue between requests fixed it. Targeted rerun passed 22/22. Synthetic inputs and mock secure storage cover serialization, replacement, concurrency, opt-in, permission and precision changes, app restart, clock changes, invalid and expired records, deletion, contact preservation, cache selection, cancellation and Test Mode. Expiry with a simulated location-free payload and permission revocation were automated checks only. The existing formatter tests exercise GSM-7 budgets. No new live segmentation or carrier test.

**Physical phone.** Debug APK 8559316447cc (SHA-256 prefix) installed in place with original install time preserved and installed hash checked. User confirmed indoors only. Test Mode stayed on. Location was enabled, precise access was reported, airplane mode was off and TNT subscription 1 was in service. Online used Wi-Fi. Offline had Wi-Fi and mobile data off and no active default network.

| Indoor condition | 6 s window | 10 s window | 15 s window | 30 s window | Source and reported accuracy |
|---|---:|---:|---:|---:|---|
| Online | 2,152 ms | 65 ms | 76 ms | 83 ms | Recent device stream, 1 s old, 20 m throughout |
| Offline | 1,821 ms | 55 ms | 84 ms | 107 ms | Recent device stream, 1 s old, 15 m throughout |

These are elapsed times to a usable result in sequential standalone probes. The later windows could reuse a warm position. They are not independent satellite cold starts. The provider path does not establish GPS-only positioning or ground-truth error. The offline acquisition timestamp advanced beyond the online fix.

1. Saving started off. Temporary consent enabled the single encrypted record. Secure XML measured 1,046 B with a fix versus 639 B after deletion. The physical check verified persistence through the configured secure backend, not a separate cryptographic audit.
2. Force-stop and cold reopen preserved the original acquisition timestamp to the displayed second and 20 m accuracy. Reported age advanced from 1 s to 55 s.
3. Offline, the simulated six-second timeout excluded both live and OS candidates. The preview used GuardME's saved fix at 112 s, 20 m. Checked the test header, labeled coordinates and last-known age without recording coordinates.
4. Manual deletion showed no saved location. Repeating the saved-only rehearsal returned no candidate. A separate offline refresh saved a recent 14 m fix in 1,737 ms. Switching saving off removed it and restored the 639 B settings file. Home showed simulation with one selected contact. Native SMS preferences remained 478 B and the last SEND_SMS access predated D2.
5. Outdoor measurements remain pending because only indoor testing was available. No real D2 SMS, delivery callback or recipient confirmation. The earlier Profile D transmission is separate.

**Recommendation.** Keep the six-second production budget. Both first indoor results arrived within it and the warm probes do not show a benefit from waiting longer. Repeat outdoors and under cold-start conditions in Test Mode before considering any increase. The next proposed live check, only after separate approval, is one manually activated link-free test with a verified eligible saved fix, explicit age, one consenting recipient, TNT 1 and native single-segment preflight. No automatic retry. Restore Test Mode, verify callbacks and obtain independent recipient confirmation. No such test is armed by D2.

## N3. Profile D3 — controlled offline saved-location verification

**Initial preparation.** The owner approved temporary encrypted saving and confirmed one consenting recipient. No D3 SMS authorization is implied. The opt-in GUARDME_D3 debug build substitutes a silent position stream and empty Android cache for the diagnostic live path only. Settings refresh still requests a real device position. The no-send rehearsal uses the same silent provider and original six-second deadline. Permission, precision, acquisition age and storage checks remain in force. This simulates acquisition failure, not the saved position. Ordinary builds omit the override.

The rehearsal uses the shared formatter and passes the actual test preview to Android's no-send segmentation probe. A successful preflight binds the selected contact and acquisition timestamp in memory for one dispatch. A missing, changed or expired fix cannot become a location-free D3 submission. Activation time and age are recalculated for a later manual activation. Native submission checks the final body independently. The three-second cancellation countdown, contact authorization, Test Mode and cooldown remain in place.

Outdoor and cold-start acquisition remain unverified. The earlier D2 offline device-stream measurement is distinct from D3's deliberate timeout.

**D3 verification, 18 December 2026.** Static analysis clean, 90/90 automated tests passed in the ordinary test configuration after changing the silent-stream test to use a real six-second wait. D3 debug APK SHA-256 prefix 9fbeaa0cf77d verified on the phone after an in-place update. Home showed simulation and one selected contact. With Wi-Fi active, Refresh Location returned a recent device fix after 2,462 ms. Acquisition 15:41:57 PHT, reported accuracy 15 m, precise permission, age 1 s at check. The encrypted store showed the same timestamp with 30-minute retention and five-minute eligibility. No coordinate values recorded here.

**Offline no-send rehearsal.** Wi-Fi, mobile data and airplane mode off, no active default network, location on, TNT 1 in service. Native permission, app authorization and cooldown checks passed. With Test Mode on, the simulated six-second timeout retrieved GuardME's own encrypted record acquired at 15:41:57 PHT. Preview activation 15:43 PHT, last known 75 s old, accuracy 15 m. Verified test header, explicit coordinate labels and age. Android divideMessage returned one 7-bit segment, 130 encoding units for this actual link-free preview. No SMS submitted. The owner subsequently authorized exactly one manual D3 test.

### D3 live result — passed, 18 December 2026

One owner-activated SOS to the same consenting recipient. Wi-Fi and mobile data off, no active default network, airplane mode off, location enabled and TNT subscription 1 in service at the pre-send checks. The final no-send rehearsal used the same encrypted record at age 208 s. Android confirmed 131 GSM-7 units in one segment, SMS permission and authorization available, 30-second cooldown clear. No refresh was required.

| Physical observation | Result |
|---|---|
| Cancellation countdown | 3,003 ms |
| Simulated fresh-location timeout | 6,002 ms, concurrent with countdown. No Android cache candidate supplied. |
| Actual saved fallback | GuardME encrypted cache, original 15:41:57 PHT device position, 281 s old at preparation, precise access, 15 m reported accuracy |
| Message | GUARDME TEST - NO EMERGENCY. Labeled latitude and longitude, last-known age, accuracy, 18 Dec 15:46 PHT activation stamp. No URLs. |
| Activation to submission | 6,144 ms |
| Native submission | TNT 1, GSM-7, 131 units, one segment via Android SMS dispatcher |
| Native sent callback | RESULT_OK (-1), +1,064 ms, 15:46:40.308 PHT |
| Native delivery callback | RESULT_OK (-1), TP-Status 0, +6,931 ms, 15:46:46.175 PHT. No reported radio error. |
| Workflow total | 13,163 ms from activation. Callback offsets above are from the native attempt. |
| App result | 1 of 1 contacts sent, segment 1/1 delivered, delivery confirmed |
| Independent receiver check | Owner confirmed exactly one copy and all fields matched the sender preview, including coordinates and timestamp. Zero observed duplicates. No retry. |

The location was real and acquired online. Only the fresh-location failure was simulated. Actual offline SMS delivery and agreement with the preview were verified. This does not establish ground-truth position accuracy, outdoor cold-start performance or behavior under a genuine GPS failure.

**Cleanup verified.** Home returned to Test Mode. At 408 s the record was marked too old for SOS. Restored saving OFF, confirmed no saved location and secure XML back to 639 bytes. Installed the standard debug APK without GUARDME_D3 in place (verified SHA-256 prefix 3a39efbf3c95). The default SOS provider is the normal device provider. Rechecked saving OFF, empty location storage, Home simulation and one selected contact after cold launch. No contact edits or additional live activations. No further location acquisition was requested during cleanup.

## N4. Opt-in automatic location refresh

The owner approved a visible Android location foreground service while locked, limited to location refresh. This supersedes the D2 foreground-only collection scope for users who separately enable this feature. Saving alone does not enable it. Motion sensors, microphone and automatic SOS triggers remain out of scope.

- More → Settings → Save Last Known Location → Automatic location refresh. Both choices persist in encrypted settings. The second switch requires location and notifications. A visible foreground notification opens GuardME. No boot start, background-location permission, cloud service or new dependency.
- Start from the open app and check immediately. Target one minute between starts. Slow to three minutes when successive distinct fixes are within 15 m, both report accuracy within 50 m, the prior fix is at most five minutes old and current reported speed is under 0.8 m/s. This is a location-based estimate. Movement starting between samples may be noticed only on the next check. Android sleep, scheduling and process termination can delay or stop checks. Reopen GuardME after removing the task or restarting the phone.
- The scheduler uses the same six-second bounded location request and single encrypted record. SOS pauses scheduled refresh and starts its own normal request immediately. Closing SOS resumes opted-in refresh. Automatic refresh never invokes the SMS dispatcher. Turning off refresh stops the service. Turning off saving also clears the record and disables refresh. Manual deletion alone allows a later check to save a new fix.
- Static analysis clean. 93/93 sequential Flutter tests passed including opt-in persistence, adaptive timing and a mocked service check covering automatic start, repeat, stop and no SMS operations.

**Physical refresh verification, 18 December 2026.** Standard debug APK 21345077502b (SHA-256 prefix) verified in place. Enabled encrypted saving and automatic refresh with owner consent. The panel showed five-minute retention. No tap on Refresh Location. First automatic device fix at 16:04:14 PHT, 20 m reported accuracy. Android reported the device asleep at 16:05:03 and 16:05:32 with the location service in foreground. Secure XML modification at 16:05:15 PHT corresponded to a new device fix at 16:05:14 PHT, 20 m accuracy, verified in Settings after unlock. The next scheduled interval changed to three minutes. SEND_SMS access remained unchanged through these checks. This verifies one locked-screen update while on USB, not extended unplugged standby, movement classification on a commute or exact wakeup timing.

**One authorized live check, 18 December 2026.** Owner manually activated standard Profile D once with one consenting recipient on TNT 1. Wi-Fi connected, mobile data and airplane mode off. No D3 override. Countdown 3,002 ms, normal fresh location lookup 1,770 ms, age 2 s at preparation, 17 m reported accuracy. Activation to submission 3,092 ms. One GSM-7 segment, 119 units. Sent RESULT_OK (-1) at 16:07:04.699 PHT (+8,783 ms from native attempt). Delivery RESULT_OK (-1), TP-Status 0 at 16:07:04.713 PHT (+8,797 ms). Total workflow 12,453 ms. Android showed 1 of 1 sent and delivered. Owner independently confirmed one matching test message on the second phone, zero observed duplicates. No retry. This check used a fresh position. The separate D3 check verified fallback.

**Final state.** Test Mode verified ON. After closing the result, Android showed the foreground notification again. Settings confirmed saving and automatic refresh ON by request, with a newer 16:08:12 PHT fix at 20 m and a three-minute next interval. Home showed one selected contact. No other SMS authorized.

## N5. Profile E — production multiple-recipient verification

**Preparation.** Both receiving phones are owned and authorized by the operator for one manual event. Initial Home showed one eligible contact. After the owner enabled both, Home showed two. Eligibility requires selection, valid contact data and distinct normalized numbers. No contacts created, replaced or removed.

**Architecture and regression checks.** One SOS coordinator snapshots recipients, allocates one random event ID, runs one countdown and starts one location request. Scheduled refresh pauses for the sheet. The dispatcher freezes the shared message, including age at preparation, and rechecks eligibility and access for each destination. A lost authorization prevents reuse. One native call per eligible recipient, separate attempt keys, native segmentation and independent callbacks. The 30-second check gates a different event ID. Same-event duplicate recipient IDs and normalized destinations are blocked separately. Polling and UI updates never submit messages. The release result sheet shows per-recipient timing and segment details without internal identifiers.

Flutter analysis clean and 95/95 sequential tests passed. The new mocked checks cover stable prepared text across changing ages, one event with distinct recipients, first-recipient failure isolation, dispatch re-entry and revoked location access before the second submission. These tests are separate from physical acceptance. Use real owner-authorized physical verification for end-to-end acceptance. No standing authorization for further transmissions.

**Release preflight.** Built and installed ARM64 app-release.apk in place. SHA-256 prefix a2b6e4eb1a46 matched the installed APK. Android debug flag absent. The project uses the local debug signing key for release-mode device testing. This is not a distribution signing setup. No test profile or timeout override configured. Two selected contacts and Test Mode ON after install. The owner separately enabled production Automatic Emergency SMS. Android SEND_SMS granted, default TNT 1 ready and registered, airplane mode off, Wi-Fi active, mobile data off, location on. Last SMS access over 20 minutes earlier. Encrypted saving and automatic refresh both ON with a recent device fix and five-minute retention.

### Profile E result — partial delivery, 18 December 2026

One manually activated production event. Two eligible recipients, one countdown (3,001 ms), one normal lookup (4,480 ms), recent precise fix aged 0 s at preparation with 36 m reported accuracy. The first submission began 4,551 ms after activation. The owner reported the final workflow time of 49,853 ms after the initially observed pending state. This includes polling and is not network delivery latency.

| Evidence | Recipient 1 | Recipient 2 |
|---|---|---|
| Submission from activation | 4,551 ms | 4,614 ms |
| Android division on TNT 1 | GSM-7, 159 units, 1 segment | GSM-7, 159 units, 1 segment |
| Sent callback, PHT | RESULT_OK (-1), 16:28:01.920, +1,024 ms | RESULT_OK (-1), 16:28:02.796, +1,845 ms |
| Delivery callback, PHT | RESULT_OK (-1), TP-Status 0, 16:28:08.061, +7,165 ms | RESULT_OK (-1), TP-Status 68, 16:28:03.251, +2,300 ms |
| Independent inbox check | Exactly one matching copy | No copy found |
| Observed duplicates | 0 | 0 |

Offsets are relative to each native attempt. Both submissions passed the same-event cooldown check 63 ms apart. The shared formatter and equal lengths are consistent with one payload. A comparison of two received copies was impossible. Only one handset confirmed receipt. The captured second segment read “sent” and the final summary showed delivery unconfirmed. A later transcription said “delivered” for that segment, inconsistent with the captured state, status code and inbox.

[3GPP TS 23.040 §9.2.3.15](https://www.tec.gov.in/pdf/3gpp/25983%202022.pdf#page=70) defines decimal 68 (0x44) as quality of service unavailable, a permanent error for this transfer with no further service-center attempts. The delivery callback result indicates a report arrived. Its embedded TP-Status determines the outcome. The code does not establish the exact carrier, routing or handset cause. Both sends succeeded, ruling out the cooldown blocking the second submission. There is no evidence establishing URL filtering or multipart failure.

**Reporting limitation.** SmsPart.record marks status 68 final but retains the sent state. SmsOutcome.pending treats sent as pending, so GuardME continued polling despite the negative report. Future correction should distinguish a final negative report from a missing report and stop polling that segment without resending. No additional transmission authorized.

**Cleanup.** Test Mode was still off when work resumed. Restored it and verified Home simulation with both contacts selected. The location refresh service was absent during the active result sheet and present after reopening. Settings showed saving and automatic refresh enabled with a newer fix. The single encrypted key and scheduler pause are supported by code and earlier tests. Continuous observation during interruption and immediate resumption timing were unavailable. No additional SMS, retry, contact edits, commit, push or Part 4 work.

### Profile E repeat — recipient-confirmed pass

The owner replaced the original South Korean receiving phone and number in Trusted Contacts and manually activated a real production SOS. The owner supplied the following diagnostic readings from that event. No simulation or additional developer-triggered event was used for acceptance.

| Workflow measurement | Observed result |
|---|---:|
| Countdown | 3,001 ms |
| Location lookup | 4,387 ms |
| Activation to first submission | 4,442 ms |
| Gap between submissions | 136 ms |
| Total workflow | 12,146 ms |
| Submitted / sent / carrier-confirmed / independently received | 2 / 2 / 2 / 2 |

| Recipient evidence | Phone 1 | Phone 2 |
|---|---:|---:|
| Submission from activation | 4,442 ms | 4,578 ms |
| Subscription | 1 | 1 |
| Encoding | GSM-7 | GSM-7 |
| Units / segments | 159 / 1 | 159 / 1 |
| Sent callback | RESULT_OK (-1) | RESULT_OK (-1) |
| Sent elapsed | 1,086 ms | 1,749 ms |
| Delivery callback | RESULT_OK (-1) | RESULT_OK (-1) |
| Delivery elapsed | 7,489 ms | 3,589 ms |
| TP-Status | 0 | 0 |
| Physical copies / duplicates | 1 / 0 | 1 / 0 |

Callback times are relative to the individual native attempts. The owner separately checked both phones and confirmed exactly one identical copy each. The emergency wording, labeled coordinates, location quality or age and timestamp matched the sender. The repeat's numerical position accuracy and source were not supplied. No earlier fix was substituted in this record.

**Investigation closed for this milestone.** The original recipient also failed to receive ordinary SMS from Android Messages. Changing both the receiving device and number resolved the observed problem. The evidence points toward the original receiving device, SIM or carrier path. Those variables changed together, so the precise cause remains unknown. The 136 ms spacing did not prevent successful delivery. The earlier 63 ms result does not establish a rate limit. No artificial delay, alternative provider or automatic retry was added.

### Delivery classification correction

The successful event preceded the code correction. The native receiver already retained TP-Status and locked final reports. Flutter continued polling every segment marked sent, even after a negative final delivery report. The dispatcher now evaluates delivery separately for each transmitted segment, preserves final reports, and stops polling once no recipient is pending. Submission acceptance, transmission failure or uncertainty, carrier confirmation and physical receipt remain separate.

| TP-Status, decimal | Interpretation and action |
|---|---|
| 0 | Delivery confirmed after a successful sent callback |
| 1–31 | Completed without positive handset confirmation. Stop waiting. |
| 32–63 | Temporary failure with possible further carrier attempts. Continue bounded observation only. |
| 64–95 | Permanent failure for this transfer, including 68. Stop waiting. |
| 96–127 | Temporary cause with no further carrier attempts. Stop waiting. |
| Missing or unsupported | Pending within the observation window, then delivery unconfirmed. Missing sent evidence remains unknown. |

The carrier may continue its own processing. GuardME never re-submits on a callback. The app counts a successful transmission separately from a failed delivery. A terminal result for one contact does not end tracking for another. No live failure was induced.

## O. Final acceptance

| Capability | Evidence and scope |
|---|---|
| Native Android dispatcher, multiple contacts | Live Profile E passed. One manual event and two independent native submissions with matching physical receipt. |
| Production formatter | Exact opening below. Link-free coordinates, single-segment GSM-7 verified on both phones. Native divideMessage checks the actual final text. Longer text may require multiple segments. |
| Three-second countdown and cancellation | Live timings above. Earlier manual cancellation and automated cancellation checks. |
| Distinct-event 30-second cooldown and duplicate suppression | Native boundary checks and regression tests. Both same-event recipients received one copy. No new rapid second live event attempted. |
| Cellular SMS without internet | Profile D and D3 passed with Wi-Fi and mobile data off. The repeat E network state was not supplied. |
| Fresh position and no-position fallback | Fresh acquisition verified on device. Profile D delivered the location-unavailable fallback. Six-second budget unchanged. |
| Offline position and encrypted fallback | D2 indoor device-stream fixes with no default network. D3 used a real encrypted fix and actual offline SMS after a deliberately simulated acquisition timeout. |
| Single-record retention and deletion | D2 replacement, restart, deletion and disable checks. Expiration, clock uncertainty and revocation tested with controlled inputs. Five-minute eligibility, configurable retention up to 30 minutes, no extended fallback. |
| Adaptive automatic refresh | One physical locked-screen refresh on USB and a transition to the three-minute schedule. One-minute moving or uncertain target. No sensor monitoring. |
| Permission, consent and Test Mode | Owner-reported Stage 1, USB permission and production consent checks. Production and debug authorization remain separate. |
| Per-recipient reporting | Real success and failure evidence preserved above. Corrected terminal classification covered by automated regression, pending physical observation in a future updated release. |
| Diagnostic isolation | Forced timeout requires debug mode plus the D3 build flag. Ordinary release uses the real provider. Production acceptance did not use a simulation dispatcher. |

Exact production opening

> GUARDME SOS! I might in danger right now. Need help. Contact me now.

### Outstanding acceptance and limitations

- Outdoor and true cold-start GPS acquisition, genuine field loss of GPS with fallback, and sustained accuracy during commuting remain open. Indoor provider results do not establish satellite-only accuracy.
- Extended unplugged background operation, battery impact, device sleep restrictions and moving-to-stationary transitions need longer physical testing.
- Physical dual-SIM selection, missing default and mid-event subscription changes remain open. Only one SIM was loaded. No automatic SIM failover.
- Live multipart reliability remains unresolved after the two earlier partial transmissions. Profile B failed with a modem error. The single-segment link-free alternative passed. These results do not isolate a URL-filtering cause or verify multipart delivery.
- Carrier reports can be absent or late. In-memory callback state can be lost on process exit. A delivery report is not a read receipt. No guarantee of assistance or exactly-once carrier delivery.

### Final verification and backup readiness

- Debug build succeeded using the existing subscription 1 debug configuration without the D3 override. Local artifact `build/app/outputs/flutter-apk/app-debug.apk` is 205,238,466 bytes. SHA-256 `16BF8ABCF1A5BC873862EBCA36C05A155AEB13E1D395F113A86927E16CBCC1D9`. Archive inspection verified the Android manifest, DEX and Flutter kernel. No app source was changed between that build and installation. The installed APK matched this entire SHA-256 digest.

- Flutter static analysis reported no issues. All 98 sequential Flutter tests passed, including three new regression cases covering TP-Status 68 with a successful sibling, temporary carrier attempts and terminal temporary errors, and missing or nonconfirming reports. No real SMS was initiated for regression testing.
- The live-accepted release (hash prefix a2b6e4eb1a46) predates the correction. The owner requested replacing it in place with the corrected debug APK. USB installation succeeded under com.example.guardme using the existing signing configuration. First-install metadata was unchanged. No uninstall, data clearing or new permission grant. Cold launch succeeded in 5,795 ms.
- Home displayed two eligible contacts. Contacts and Settings opened. Automatic Emergency SMS showed authorized with Test Mode overriding it, Android SEND_SMS granted and default SIM ready. Saving and refresh remained on with five-minute retention. The displayed encrypted fix advanced from 20:26:19 to 20:27:37 PHT across the update. Android Back cancelled a Test Mode countdown at approximately 1.7 seconds. Home returned, the location service resumed and SEND_SMS access did not advance. No crash was observed. This was a cancellation smoke check only. Corrected negative delivery remains automated-only.
- GitHub preflight verified main at 9b26b6e and the annotated Part 1 tag v0.1.0. The Part 3 milestone tag is v0.3.0. Generated APKs, local Android settings and signing credentials are excluded. The report omits actual personal numbers and GPS coordinates.
- Distribution requires separate release signing and review of SMS permission and location-service requirements. Local device testing used the project's existing signing setup.

### Production readiness audit

No personal destination, real fixed coordinate, API key, sensitive log statement, alternate SMS provider or automatic resend was found in the reviewed app code. Regression fixtures are synthetic. The debug Settings probe uses a synthetic origin solely for no-send format checks. D3's forced timeout requires a debug-only compile flag absent from this build. The installed debug APK deliberately restricts live diagnostics to one recipient, the selected diagnostic subscription, one test-labeled segment and explicit rearming. Release operation retains the approved production opening and multi-recipient behavior. Debug and release consent keys are independent. Seeing the same switch state does not mean the two authorizations are interchangeable.

The coordinator and dispatcher each reject re-entry. Android checks the same-event recipient and normalized destination fingerprint, and persists a 30-second gap between distinct events. Per-segment submission, sent and delivery evidence remain independent. A negative report can coexist with successful transmission. A mixed transmission result still requires inspecting each contact. Polling only reads results. No new transmission delay, retry, dependency or database was introduced.

## P. Part 4 technical readiness — planning only

| Area | Existing reusable components | Work requiring a separate prompt |
|---|---|---|
| Sensor acquisition | Kotlin MainActivity method channels and Android SDK | Use SensorManager with an accelerometer availability check and one listener. No accelerometer plugin or detector currently exists. Keep high-rate samples native. |
| Shake and hard impact | Existing motion sensitivity and hard-impact UI previews | Use a bounded in-memory window. Evaluate repeated alternating acceleration separately from an isolated impact peak and recovery. Tune thresholds with device traces before any live action. |
| Trigger and cancellation | SosCoordinator, SafetyLocation, SafetySettings, encrypted recipients, three-second countdown, native delivery and cooldown | SosTrigger is manual-only. Add a distinct candidate state and suppress overlapping events. Require sustained evidence, hysteresis, a quiet period and accessible cancellation. Test walking, commuting, potholes, phone placement and drops. |
| Locked screen and lifecycle | LocationRefreshService, visible notification, notification permission, activity lifecycle hooks and automatic refresh stop logic | Reuse lifecycle patterns. The service is location-specific. Current native submission requires foreground focus and the modal cancels on backgrounding. Locked-screen location success does not verify locked-screen SOS. Review permitted service types, notification interaction and a safe cancellation path before implementation. |
| Listening and consent | Dashboard and More contain preview voice, motion, sensitivity and protection controls. SafetyStorage supports durable opt-in settings. | No operational silent-listening preference or microphone pipeline was found. Do not infer monitoring consent from SMS or GPS settings. Keep voice work separate, on-device where practical, with no raw conversation retention. |
| Battery and privacy | Existing adaptive scheduling, encrypted preferences, location and notification permissions | Use bounded processing, modest sampling and supported batching. Stop listeners on disable or teardown. Measure unplugged screen-off drain, latency, missed detections and false positives on real hardware. Retain no movement history. |

Current runtime dependencies are Flutter, geolocator and flutter_secure_storage. Prefer the installed Android SDK and existing Kotlin bridge. The manifest declares coarse and fine location, SMS, notifications and foreground service permissions including location. It does not grant microphone access. Keep experiments local and sequential on the USB device. No emulator, backend or heavy model is required for this proposed work. No Part 4 functionality is implemented.
