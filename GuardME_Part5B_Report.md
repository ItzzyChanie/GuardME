# GuardME Part 5B — Interactive map

See the [performance and reliability review](GuardME_Part5B_Performance.md) for the latest measurements, test counts and release settings.

**Approved and accepted on 22 December 2026.** The owner confirmed that all manual acceptance tests passed on the physical Vivo V2061 and accepted all known limitations for the thesis. The accepted release passed Flutter analysis and all 144 automated tests. Its private APK was 55,409,411 bytes. Earlier measurements below describe intermediate builds.

The accepted scope covers the interactive map foundation. No route or safety assessment is inferred from the map. Preserve this implementation and Geoapify configuration. Part 5C requires a separate implementation prompt and explicit approval. See the [engineering handoff](GuardME_Part5B_Handoff.md).

## Changes

- `lib/features/map_preview.dart` replaces the illustration, route, sample markers, microphone and reporting form with a Flutter map, foreground location, autocomplete, selection, controls, linked credits and an unavailable assessment. The starting view is the Philippines. Only a real device fix can add the blue marker. Recenter requests another fix. A late fix does not undo a pan or destination selection.
- `lib/services/map_client.dart` isolates Geoapify requests. Only tile coordinates or search text with a rounded viewport center and PH filter are sent with credentials. The provider also sees network metadata such as IP address. No contacts, SMS, saved emergency coordinates or history are read by the client.
- `lib/features/dashboard.dart` removes the reporting metric and sample facilities. The remaining two cards share the row. Alerts Sent still reads History.sent. `lib/features/account_preview.dart` corrects onboarding.
- Removed unused files in `assets/stitch/` named evidence.jpg, incident.jpg, map.jpg, route.jpg, police.jpg and hospital.jpg.
- `android/app/src/main/AndroidManifest.xml` adds Internet access. `pubspec.yaml` and `pubspec.lock` add flutter_map 8.4.0, latlong2 0.10.1 and url_launcher 6.3.3. Existing transitive http 1.7.0 is now direct. Geolocator remains unchanged.
- `.gitignore` excludes the local key file. `test/map_test.dart` covers map behavior and failure cases. `test/safety_test.dart` replaces the obsolete reporting flow. No changes to dispatch, history calculations, native triggers or Part 4C.3.

## Setup, cost and privacy

1. Create a dedicated Free project at [Geoapify MyProjects](https://myprojects.geoapify.com/). Decline any upgrade. Check usage by key in MyProjects.
2. Use the local file `guardme.local.json` beside pubspec.yaml with a single JSON string named `GEOAPIFY_API_KEY`. Build with `flutter build apk --release --dart-define-from-file=guardme.local.json`. Without the key, the map shows setup guidance and search stays disabled.
3. Keep this APK private. Keys compiled into Android apps can be extracted. Do not share build intermediates or logs. Use a dedicated key and rotate it after exposure. [Key restrictions](https://myprojects.geoapify.com/help/api-keys/) include fixed public IPs for controlled testing. A changing cellular IP can break that restriction. Web referrers and CORS do not authenticate Android apps. No Android package/signature binding is documented. Reassess a free proxy before public distribution.
4. [Geoapify Free](https://www.geoapify.com/pricing/) projects ₱0 recurring provider cost within 3,000 credits/day, no card or paid subscription. Published soft quota handling describes upgrade requests and possible blocking, with no automatic overage billing described. Mobile integration is documented in the [mobile tutorial](https://www.geoapify.com/tutorial/maplibre-react-native-geoapify-map-tiles/). No direct public OSM tile server, separate OSM subscription or routing service is used. Recheck openrouteservice Standard registration, quota and client terms before Part 5C. No routing account or billing was configured.
5. [Raster tiles](https://www.geoapify.com/map-tiles/) use flutter_map caching, 512 px tiles at a zoom offset of −1, no speculative downloads outside the viewport and a one-tile retention margin. [Autocomplete](https://apidocs.geoapify.com/docs/geocoding/address-autocomplete/) waits 220 ms (380 ms for consecutive edits 160–370 ms apart), requires three characters and asks for five Philippine matches. Search terms and results stay in memory on the map screen and are never written to disk by the app. Coverage of names, addresses and establishments varies. The viewport bias is rounded to two decimal places. Tile coordinates can still reveal the viewed area.
6. The local limiter permits four tile starts per rolling 200 ms and ten per second, with at least 500 ms between autocomplete starts in a separate queue. It counts attempted tiles at 0.25 credit and searches at one, stops at 2,500 credits per UTC day per running process, and pauses after authentication or quota errors. Restarting resets local counters. MyProjects is authoritative across devices. No automatic paid fallback.

## Initial verification

Flutter analysis found no issues. All 127 tests passed with one worker after updating the obsolete report icon expectation in `test/history_test.dart`. This retains the emergency history warning test. The new tests cover PH filtering, bias rounding, malformed rows, network errors, quota backoff, budget reset, GPS, movement, zoom, recentering and denied or disabled location. The local key returned a PNG tile and Philippine Rizal Park suggestions in direct HTTPS checks after a search timeout. [HeiGIT](https://api.heigit.org/) confirms a free Standard key but the landing page does not explicitly address card requirements. No routing setup was attempted.

## Earlier physical device observations

**Keyboard fix installed successfully.** The universal APK at `build/app/outputs/flutter-apk/app-release.apk` is 55,245,571 bytes versus 53,207,744 bytes before Part 5B, up 1.94 MiB (3.83%). On that build, cold activity startup took 2.15 s. With the keyboard fully open, the Rizal Park query returned five suggestions. Selecting the flag pole closed the keyboard and displayed the pin. A transient connection warning cleared after Retry. Clearing the destination and recentering restored the blue dot with reported accuracy ±16 m. Map PSS was 135,388 KiB. Analysis and all 127 tests passed again after the keyboard fix.

Vivo V2061, Android release build, in-place update. No emulator, SMS, real SOS or destructive permission changes. With Location off, GuardME showed the disabled state. After enabling Location, the phone returned fixes with reported accuracy of ±17 m and ±20 m. The blue dot was visible after recentering. These are device estimates, not independently measured errors. No coordinates are recorded here.

The Philippines map displayed real labels and linked attribution. Viewport samples changed with pan and both zoom controls. Searching Rizal Park returned places including the hotel, musical fountain and flag pole. Selecting the flag pole on Roxas Boulevard produced a purple pin. Some tile loads showed a connection warning. The first keyed build also exposed intermittent keyboard dismissal. The updated layout preserves the search field across keyboard resize, covered by the widget test.

Single readings on the first keyed release showed 106,010 KiB total PSS on Home and 151,199 KiB on Map, a difference of about 44 MiB including tiles and UI. A prior running Home instance was 102,305 KiB. Cold Android activity startup was 2.22 s. These samples do not establish steady-state memory, battery use or frame rate. The Gradle configuration uses debug signing for release. Keep this build on private test devices.

Permission denial and offline search were tested with doubles. The owner subsequently confirmed the manual checks below, including offline recovery, permissions, pinch gestures and Test Mode behavior. No live dispatch checks were performed.

## Follow-up on blank tiles

Tile updates during movement are throttled to 120 ms with a final update when movement stops. Up to six tile requests run concurrently. A single 512 px tile covers the same area as four 256 px tiles, with larger labels and potentially fewer local details at the same zoom. GuardME checks the PNG signature and end marker before caching and retries transient failures up to twice with backoff. Failed tiles are evicted when they leave view. Access and quota errors do not trigger automatic retries. Autocomplete retries a temporary failure once and cancels stale searches. All retries count toward the local budget. Only failures in the current viewport trigger the tile warning. New areas can still be blank temporarily on slow connections. Offline coverage is limited to cached tiles.

The first retry requests the same XYZ tile at standard resolution. It may look softer. A second retry requests high resolution again if necessary. The map can still have gaps during a sustained outage. A separate laptop test also experienced 20-second network timeouts. The source of those delays could not be isolated to Wi-Fi, the network path or Geoapify.

Flutter analysis passed and all 135 tests passed, including eight additional map tests in `test/map_test.dart`. The follow-up release installed on the Vivo was 55,327,491 bytes. Davao City Hall search and selection succeeded. Visual checks confirmed the missing upper-right tile rendered and the map filled the screen after zooming and two long drags. These checks were made after loading, not during every animation frame. Map PSS after movement was 157,375 KiB.

[Geoapify's daily reset](https://www.geoapify.com/free-maps-api/) is separate from the local process counter, which rolls over at 08:00 in Manila. The provider's exact reset hour was not verified. See [credit prices](https://www.geoapify.com/pricing-details/). Each autocomplete request costs one credit and each uncached tile request costs 0.25 credits.

## Autocomplete follow-up

A single edit waits 220 ms instead of 550 ms before requesting suggestions. The reliability follow-up adds adaptive timing for slower edits. The keyboard Search action can skip this pause. The separate two-search-per-second limit still applies. The first search attempt times out after three seconds with one retry of up to ten seconds. No change to tile timeouts.

The map keeps up to 24 successful queries in memory for five minutes each, keyed by normalized text and rounded map center. Exact repeats use no additional credits. Partial matches can appear immediately while updated results load. A new query still depends on network and provider response time. [Geoapify permits caching suggestions](https://www.geoapify.com/address-autocomplete/). Leaving the Map tab clears this cache.

Analysis passed and all 138 automated tests passed, including cache expiry, area isolation, bounds and repeat search credit checks.

The autocomplete APK installed on the Vivo was 55,393,027 bytes. The first uncached "Rizal Par" request failed. "Rizal Park" returned five suggestions, and backspacing and retyping both produced suggestions. The 330 ms improvement is the reduction in the typing delay only. End-to-end network latency was not measured.

## Vivo acceptance record

All results below come from the owner's physical-device acceptance confirmation on 22 December 2026.

| Manual check | Result |
|---|---|
| Test Mode, settings, history and Alerts Sent baseline | Passed |
| Home analytics, removal of sample facilities, onboarding and unchanged alert count | Passed |
| Online labels, linked attribution and removal of simulated map features | Passed |
| Foreground fix, accuracy, pan, pinch, zoom buttons, repeated zoom returns, recenter and leaving Map | Passed |
| Street, address and establishment suggestions, purple pin, clear and rapid edits without stale results | Passed |
| Uncached pan, offline search errors, Home access, connectivity recovery and retry | Passed |
| Location disabled, denied and approximate access, recenter and settings restoration | Passed |
| Test Mode SOS cancellation and simulation, contacts, history, protection settings and unchanged production counters | Passed |
| Owner review and acceptance of remaining limitations | Passed |

Live emergency delivery was outside this acceptance checklist. No further Part 5B performance work or provider change is requested.
