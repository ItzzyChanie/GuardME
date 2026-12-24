# GuardME Part 5G | Final production acceptance

## Decision on 24 December 2026

The owner officially closed Part 5 after reviewing the physical test results, permissions and API key findings. The recovery tag is `part-5g-accepted`. This closes the feature milestone only.

The owner completed and approved the final physical checklist on the Vivo V2061. Part 5G covers the workspace based on [part-5f-accepted](https://github.com/ItzzyChanie/GuardME/tree/part-5f-accepted), including the owner's UI changes, branding, profile, guides, settings and SOS countdown behavior. Public distribution remains on hold.

## Automated checks

| Check | Result |
| --- | --- |
| Flutter analysis | No issues |
| Flutter test suite | 237 passed, including routing, location, cache expiry, offline restoration, environmental estimates, search cancellation, profile, guides and SOS timers |
| Native JVM checks | All seven passed. Compass, motion timing, receipt handling, shake detection, SOS gate, Quick Settings tile and widget |
| Screen review | Reviewed Home, Map, Contacts, Tips, More and Settings at 360 × 760 with test data. The widget test uses an unconfigured map. Live provider checks are separate. |
| Repository hygiene | Local map configuration and APK ignored. No tracked APK, app bundle, signing store or local key configuration found. |

The SOS tests used simulated or isolated inputs. No real emergency, SMS, call, shake trigger or active navigation test is part of this review.

## Android candidate and Vivo checks

The offline release build succeeded. Gradle found packaging up to date. The resulting APK matched the existing Vivo installation before and after a data-preserving reinstall. This was an in-place build with cached outputs, not an independent clean build.

| Evidence | Result |
| --- | --- |
| Candidate | `com.example.guardme` version 0.5.0, build 3 |
| APK SHA-256 | `7db354668f8ee9387b9c0ac4d4a9b3fd91dcaee46a79219544eefec31a96a7a8` |
| Internal APK checks | Signature verifies, debugging disabled, launcher present, ZIP intact, branding present, no local config file or signing store found |
| Compiled provider checks | Both local map key values present in ARM64, ARMv7 and x86-64 libraries. No GMPerf marker detected |
| Public checks | Failed both the debug signer and example package checks |
| Vivo V2061, API 31 | Install succeeded. Android reported a cold launch of 2,667 ms in one run. This is activity startup time, not time to load tiles |
| Map | Opened from the bottom tab. Nearby facilities, zoom in and out, recenter and route comparison controls present. No setup, offline or connection warning observed |

The phone check covered startup and opening Map only. It did not measure tile completeness, repeat live search timing, test profile photo permissions, verify a cold offline restart or start guidance. The [5F.1 timings](GuardME_Part5F_Report.md) belong to the earlier build.

## Reproduce the Android checks

Run from the project root with the existing Flutter SDK, Android SDK and private local configuration. Keep performance diagnostics off. The screen test writes images under the ignored build directory.

```powershell
flutter analyze --no-pub
flutter test --no-pub --dart-define=LABEL=5g- -r expanded
flutter build apk --release --no-pub --dart-define-from-file=guardme.local.json
python -B tool/check_release.py --build-tools "$env:LOCALAPPDATA\Android\Sdk\build-tools\36.0.0"
```

The candidate build used the equivalent offline Gradle release task with cached dependencies and both local provider definitions. The APK check uses Android's signature verifier and packaging tools. It checks the compiled map keys locally without printing them. The check for the GMPerf marker applies to this app's map instrumentation. Add `--public` to enforce two additional project checks for signing and application identity. This is a limited packaging check, not a store approval or a security audit.

## API keys and application permissions

This review used the release APK above, its Android manifest, app source and the active Vivo user's permission grants. No account settings, credentials, app permissions or signing settings were changed.

### API keys

* The 187 tracked and non-ignored workspace files scanned contained no exact match for either current key. Git ignores `guardme.local.json` and the APK. This check does not certify historical commits or copies elsewhere. Both keys are present in the compiled APK, so anyone receiving it could potentially use the same quota.
* Geoapify receives tile requests, autocomplete text and viewport bias, facility search centers, and motorcycle route endpoints. The code uses HTTPS, checks provider hosts and disables redirects on authenticated requests. Geoapify keys travel in URLs. Keep full request URLs out of logs and crash reports.
* Walking and driving directions use HTTPS to HeiGIT with the openrouteservice key in the authorization header and route coordinates in the request body. Redirects are disabled.
* Local limits include 2,500 Geoapify credits per day, 80 Places starts per day and 1,800 directions starts per day with 35 per minute for openrouteservice. These counters are in process memory. They reset after process termination and cannot enforce a shared limit across installations.
* The private dashboards were unavailable. Enabled restrictions, actual plan ceilings, other consumers, alerts and usage history remain unknown. Check each account before distributing. Use separate production credentials and monitor shared usage. [Geoapify's key controls](https://myprojects.geoapify.com/help/api-keys/) include origins, referrers and IP addresses. Browser restrictions are a poor match for the current native client. A phone's IP can change. If stronger control is needed, evaluate a provider-permitted, authenticated backend with request limits and restricted server credentials. Account for the added handling of users' locations.

### Android permissions

The APK targets SDK 36 and requests ten Android permissions plus one app-specific receiver permission. The active Vivo user granted approximate location, precise location and SMS sending. An OS grant alone does not establish the saved GuardME test mode or SMS authorization.

| Packaged permissions | Purpose and review |
| --- | --- |
| INTERNET, ACCESS_NETWORK_STATE | Maps, search, directions and connection status |
| ACCESS_COARSE_LOCATION, ACCESS_FINE_LOCATION | GPS, nearby search, route origin and optional SOS location |
| SEND_SMS | Direct emergency texts. Prepare the [Google Play declaration](https://support.google.com/googleplay/android-developer/answer/10208820?hl=en) before a Play release. Approval remains unverified. |
| FOREGROUND_SERVICE, FOREGROUND_SERVICE_LOCATION, FOREGROUND_SERVICE_SPECIAL_USE | Location refresh and user-enabled shake monitoring. Document the visible controls, stop action and purpose of each type for [Play review](https://support.google.com/googleplay/android-developer/answer/13392821?hl=en). |
| POST_NOTIFICATIONS, WAKE_LOCK | Service notifications and processor wake time for monitoring. Verify notification denial and battery behavior on newer Android devices. |
| DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION | App-specific protection for broadcast receivers |

The APK does not request background location permission, microphone access, phone contacts, direct calls, SMS reading, broad photo library access or camera permission. Profile photos use external Android capture or file selection. Location refresh can continue with a foreground service. Describe that behavior explicitly in user disclosures. No unused sensitive permission was identified that could be removed without reviewing the affected feature.

## Before public distribution

1. Replace the debug signer in `android/app/build.gradle.kts` with the owner's release signing setup. Keep credentials outside Git. Preserve a compatible installer for current testers.
2. Confirm a permanent application ID. The internal candidate uses `com.example.guardme`. Changing it creates a separate app on the device. Plan how existing users keep their data before switching.
3. Confirm the provider keys and usage limits intended for distribution. The app includes the two compiled key values. Keep the APK private while it uses local development credentials.
4. Review the packaged SMS, location and foreground-service permissions and the data disclosures for the intended distribution channel. Verify the final signed build again before publishing.

## Physical checklist approved by the owner

* Check the updated Home, Contacts, Tips, More, profile and Settings screens. Confirm your saved preferences still appear. Leave emergency activation controls untouched.
* Open Map, preview a familiar destination, switch route alternatives if available and expand the environmental sheet. Check the estimate or insufficient-evidence state, score color and data coverage. Stop at preview.
* Open Nearby, try My GPS twice and switch categories. Confirm that a slow search can be cancelled and earlier results stay labeled.
* If repeating the offline check, keep GuardME open and restore the loaded route after a tab change. A process restart discards the route. See [Part 5F](GuardME_Part5F_Report.md) for scope and prior measurements.

Active navigation remained deferred. The owner reported passing the checklist as a whole. The automated device observations above describe a separate, narrower check.
