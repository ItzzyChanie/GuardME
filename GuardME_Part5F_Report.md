# GuardME Part 5F | Floating environmental information sheet

The owner approved Parts 5F and 5F.1 on 24 December 2026 after testing the update on the Vivo and confirming that searches felt faster. The recovery tag `part-5f-accepted` covers both parts. Physical testing of active navigation remains deferred.

The starting point is [part-5e-accepted](https://github.com/ItzzyChanie/GuardME/tree/part-5e-accepted), commit `396de479cc85fe36c880bbdee86b65c1770ae6ee`. Part 5F is separate from that recovery snapshot.

## Map behavior

* Choose a destination and wait for directions. The rounded sheet floats above the map credits and bottom tabs. It reserves space for search. Drag the handle to switch between a compact estimate, route controls and expanded details. Tap the handle or score to change the sheet height. The uncovered map still supports pan and zoom.
* The header shows the selected route's Part 5E estimate, color and progress bar. Insufficient evidence leaves the number unavailable. The map does not turn a route estimate into a rating of the user's current location.
* Open **Compare routes** or **Road data coverage** to review the underlying observations. The scoring model, thresholds, ranks, time estimates and manual route selection remain unchanged. Opening the sheet does not request new directions or facility data.
* An assistance shortcut shows the closest result in the available assistance page by straight-line distance from the search center. During comparison that center comes from the shared area near the fastest route's midpoint. It may be far from the phone. On the idle map the shortcut uses the displayed assistance search. A public-place search, expired page or empty page offers **Nearby facilities** instead.
* Tap a facility to inspect its details. Previewing directions is a separate action that replaces the destination. Offline, the details remain available while fresh and new directions are disabled. A mapped facility may be closed, inaccessible or unstaffed.
* Active navigation keeps the existing guidance panel and controls. The new sheet cannot start navigation without **Start navigation**. No background tracking, new paid service, extra map provider or changes to SOS dispatch were added.

## Verification on December 24, 2026

* Flutter analysis found no issues. All 220 tests passed, including sheet gestures and scrolling, route preview integration and assistance cache validity.
* Installed the release build over Part 5E on the Vivo V2061 with app data preserved. The installed APK matched the local release build by SHA-256.
* In the walking preview, switching alternatives changed the estimate from insufficient evidence to 71/100. Checked the compact sheet and the visibility of **Start navigation** after correcting clipping.
* On a repeat run, walking directions timed out twice. The motorcycle preview loaded. Dragging the sheet up and scrolling showed the route controls, 78/100 estimate, 96% data support and an assistance result. Opening and dismissing facility details returned to the same motorcycle preview. The cause of the walking timeouts remains unknown.
* The owner confirmed that the offline restoration test passed on the Vivo. This covers restoring the last route within the same app session. Closing the app process discards the route.
* The owner deferred physical testing of active navigation.

## Acceptance checks

1. Try both a single route and multiple alternatives. Check that each score agrees with its route card.
2. Drag the sheet down and pan the uncovered map. Expand the sheet and scroll the comparison. Tap the handle to return to the top.
3. Open a mapped facility, dismiss its details, and confirm the original preview is still selected.
4. Check availability messages with a missing or expired assistance sample. Confirm old details do not appear as fresh results.
5. **Passed on the Vivo** — Restore the last route offline, check the floating sheet and reconnect.
6. **Deferred** — Verify guidance controls during active navigation.

## Part 5F.1 | Search performance

* The hospital shortcut opens Nearby. The separate plus control zooms the map. **My GPS** uses the device position, then checks the session cache before contacting Geoapify. **Map center** bypasses the GPS wait. GuardME has no intermediate server for these queries.
* Nearby can now use an Android position reported within 50 m and at most 30 seconds old. It shares the map's permission-checked lookup while the live fix continues. The map does not silently move the facility search to a different center after results arrive. A recent reading can still lag behind a moving user. Navigation and SOS retain their existing rules.
* The 15-minute cache still requires the same category and radius and a center less than 100 m away. Equivalent pending requests are shared with route analysis. Prior rows remain labeled during a lookup. Cancel or change category to discard a search without interrupting another consumer of the same data.
* Background route samples yield to interactive searches for up to three queue turns. The app keeps its pooled HTTP clients, 500 ms spacing, and 80-start daily Places limit. A foreground Places query can retry once after a socket or server failure within the first four seconds. The retry consumes another budgeted request. A full timeout, denial, invalid payload or background-only request does not trigger a Places retry. The 25-second request timeout remains in place pending more field measurements.
* Autocomplete waits 160 ms instead of 220 ms after fast edits. The longer 380 ms delay remains for intermediate typing speeds. Existing cached suggestions, cancellation and stale-response checks remain active.
* To measure, build with `--dart-define=GUARDME_MAP_DIAGNOSTICS=true`. The opt-in GMPerf events distinguish GPS, cache status, queue time, response headers, download completion, parsing and the first result frame. Request numbers are temporary. The events omit coordinates, query text, keys, URLs and facility names.

### Controlled comparison

With an accurate last-known Android position, a silent live stream and matching cached facilities, the previous widget displayed results after 11.6 seconds of simulated time. The updated widget displayed them on the first pump without advancing the test clock. The baseline found both a map label and a list row. The updated assertion allows both. This measures the GPS wait under controlled conditions. Real rendering and network latency vary.

### Verification

Flutter analysis found no issues. All 227 tests passed. The seven new checks cover location quality, early cache display, foreground priority, retry accounting, quota denial, cancellation during GPS lookup and preservation of a shared route request.

On the Vivo with the original Part 5F release, the first My GPS assistance search was still loading at the four-second check and subsequently reported a connection error. The second search displayed results by the next four-second check. The original release lacked phase timings. The device checks cannot isolate network latency from provider delays or establish a percentage speedup.

Installed the Part 5F.1 release over the previous app with data preserved. Installed and local SHA-256 matched `b1b0492d82dae8d6ffe85246c0b71dce9cb0d230b1feecd931d675a93f3ea65a`. The first assistance lookup showed results at the first check after a four-second wait. Repeating My GPS and switching to Public places also returned mapped facilities. These checks included automation overhead.

### Vivo V2061 timings

Each row is one observation from the optimized release. Times end at the first result frame. A manual refresh bypassed the cached page.

| Operation | Observed time | Breakdown |
| --- | ---: | --- |
| My GPS with cached assistance, waiting for location | 2,008 ms | 1,978 ms for location, no Places request |
| Assistance refresh | 1,435 ms | 0 ms queued, 1,222 ms to headers, 1,405 ms total HTTP, 2 ms parsing |
| Repeat My GPS with a current position | 25 ms | GPS and cache each below timer resolution, no Places request |
| National Museum autocomplete | 1,100 ms | 1 ms queued, 899 ms total HTTP, suggestion visible |

The location wait and remote request each dominated different searches. HTTP time includes the network and service. It cannot identify which caused the earlier intermittent failure. The temporary Android Flutter log setting was restored after both timing checks. No navigation was started or connectivity settings changed. Offline restoration passed on Part 5F. On Part 5F.1 offline behavior was regression-tested in automation only.
