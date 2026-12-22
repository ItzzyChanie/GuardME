# GuardME Part 5B · Vivo performance and reliability review

22 December 2026 · Vivo V2061 · No emulator, bulk downloads, provider switch, billing changes, Part 5C work or live SMS sends.

## Findings

1. **Network waits dominate uncached views.** Across 18 successful fresh tile downloads in the expanded run, elapsed time from the start of an attempt through the complete body was 567–2,156 ms, median 975 ms. This includes connection establishment, network travel, provider processing and transfer. It cannot isolate the user's Wi-Fi from the wider network or Geoapify. Five conditional HTTP 304 responses took 97–575 ms in the baseline and five took 89–524 ms in the comparison. No 403, 429 or 5xx occurred on the measured device runs.
2. **The local limiter did add visible delay.** It staggered four requests over 306 ms even when no other work was pending. In the revised four-tile burst the measured queue wait was 0 ms for all four. A six-tile destination still queued the last two by 179–196 ms. Search used an independent queue and waited 0–1 ms even during tile activity. Both use the same credit guard and the phone's network. A failed initial landmark lookup timed out after 3,002 ms, then the retry hit a socket error after 8,004 ms. A new lookup succeeded. No evidence identifies quota exhaustion as the reason for this failure.
3. **Returning to a cached view exposed a separate issue.** During the interim instant-display experiment the probe did not detect target tiles for 18 seconds after zooming back to a previous view despite no new network calls. The flutter_map 8.4.0 instant path prunes synchronously on load completion using the camera from the widget context. This can remove tiles during a synchronous cache hit and camera change. This is a likely mechanism, not proven as the only cause. The final build uses a 32 ms fade starting at 95% opacity to defer pruning. It does not ship the instant-display experiment.
4. **Rendering was usually much faster than downloading.** The comparison recorded 753 frames with a 95th-percentile Flutter build duration of 7.9 ms and raster duration of 9.5 ms. Six raster durations exceeded 16.67 ms. The shorter baseline had 167 frames, 12.2 ms build and 9.0 ms raster at p95, one raster over 16.67 ms. The gap between complete download and a ready image in the instant-display trial was 12–39 ms on 14 tiles. That is a proxy including image decode and framework scheduling. It does not isolate hardware decode time. The original fade was configured for 100 ms. Frame times alone cannot detect missing tiles.

## How measurements were made

Two opt-in Android release runs drove the real map and search functions on the same phone. They used the existing app cache, GPS, connection and key. A temporary observer sampled target tile rectangles clipped to the map every ~33 ms. It counted tiles with a decoded image at ≥90% opacity. The denominator is the full 393 × 639 logical-pixel map viewport including areas under controls. The temporary timing panel and scripted actions were removed before compiling the ordinary release. Timing includes map state changes and excludes ADB install or tap overhead. No credentials, coordinates of the phone, contact data or query bodies were logged. An earlier discarded run warmed the disk cache. Its Android log output was incomplete.

The phone reported a 2.75 pixel ratio. The layer explicitly requests 512 × 512 Geoapify @2x raster tiles with zoom offset −1, without simulated retina subdivision. Each covers four standard tile footprints at the next zoom. One decoded RGBA tile is roughly 1 MiB. Existing image caching and flutter_map's built-in persistent native file cache remain enabled. The latter uses HTTP freshness and a default 1 GB soft limit checked when the cache initializes. Android can reclaim it. No new dependency or offline area download. No offscreen prefetch, one-tile retention, throttled movement updates every 120 ms, obsolete request cancellation and pooled HTTP connections remain in place.

### Map measurements

All times below are milliseconds. Each triple gives first visible target tile / 80% area / 100% area. These are single observations. “Trial” means the measured burst and instant-display build before the final pruning adjustment. A dash means no valid measurement. The two cold views used the same zoom and four tiles on different nearby public city blocks. They were deliberately distinct to avoid reusing cached responses.

| Action | Before | Trial | Tile attempts before / trial |
|---|---:|---:|---:|
| Open to GPS-centered view | 2,170 / 2,204 / 2,238 | 2,212 / 2,247 / 2,247 | 3 / 3 |
| Jump to previously visited Cebu view | 173 / 173 / 173 | 33 / 33 / 70 | 0 / 0 |
| Horizontal pan to neighboring cached view | 137 / 137 / 137 | 69 / 69 / 69 | 0 / 0 |
| Zoom in one level, cached | 140 / 174 / 174 | 68 / 68 / 68 | 0 / 0 |
| Return to prior center and zoom | 137 / 137 / 137 | Not detected by 18,000 | 0 / 0 |
| Recenter with GPS | — | 1,743 / 1,743 / 1,743 | 0 / 0 |
| Select returned destination | — | 649 / 1,305 / 2,104 | — / 6 |
| Four uncached tiles near Iloilo | 1,091 / 1,895 / 1,895 | 593 / 1,139 / 1,139 | 4 / 4 |
| Jump to Manila and search concurrently | — | — | 3 / 3 |
| Separate uncached jump and Burnham Park query | — | — | — / 4 |

Opening includes the foreground fix. The first national overview tile appeared at 686 ms before and 358 ms in the trial. Once the phone recentered, six fresh disk hits filled the local view. An older overview request was canceled in each run. Neither a faster GPS fix nor a faster initial GPS-centered map is demonstrated. The baseline recenter sampler counted the previous frame before the fix, so that result is excluded. The baseline's last query had no match to select. The four cold tiles transferred 917,397 bytes before and 273,247 in the trial. Transfer size, server cache, location and radio conditions are confounders. The 756 ms difference in time to 80% coverage is observed, not a guaranteed speedup.

### Cache and requests

| Metric | Before | Trial |
|---|---:|---:|
| Fresh disk reads / disk lookups | 16/22 (72.7%) | 16/40 (40.0%) |
| Conditional checks / new misses | 6 / 0 | 6 / 18 |
| Tile starts / unique tile IDs | 6 / 6 | 24 / 24 |
| Successful tile bodies / HTTP 304 / canceled | 0 / 5 / 1 | 18 / 5 / 1 |
| Autocomplete requests | 6 | 10 |
| Estimated attempted credits at local prices | 7.5 | 16 |

The trial deliberately added uncached views and queries. On the matched views the disk hit rate was identical. The combined decrease is not a cache regression. Active and decoded-memory reuse bypass the disk hook and are excluded from the disk hit denominator. No duplicate tile downloads were observed. Conditional requests, attempts that timed out and canceled requests count locally. Actual account debit can differ.

### Search measurements

Elapsed milliseconds from final edit to result state, including debounce, sampled every 20 ms. These measure fetching and parsing, not keyboard animation or painting the list. Request counts include retries. All text queries used real public destinations.

| Query | Before ms / calls | Trial ms / calls | Outcome |
|---|---:|---:|---|
| Rizal Park while moving to Manila | 1,219 / 1 | 11,645 / 2 | Five suggestions before, timeout then socket failure in trial |
| Exact repeat | <1 / 0 | 1,190 / 1 | Five. Trial's failed first query had nothing to cache |
| Ayala Avenue | 1,117 / 1 | 923 / 1 | Three |
| 6766 Ayala Avenue Makati | 1,516 / 1 | 1,461 / 1 | Five candidates, no claim of exact address verification |
| Barangay Lahug | 858 / 1 | 904 / 1 | Three |
| Los Baños Laguna | 978 / 1 | 987 / 1 | Five |
| SM City Cebu with quick edits and backspace | 875 / 1 | 796 / 1 | Both returned HTTP 200 with an empty result list |
| SM Mall of Asia | — | 908 / 1 | Five, selected first result |
| Burnham Park while four uncached tiles were downloading | — | 1,204 / 1 | Five |

The original 220 ms delay already produced one call during a rapid 130 ms typing sequence. It can start unnecessary prefixes during slower edits. For example, at 250 ms between characters it would schedule a call after every eligible edit. The two-per-second gate and cancellation may still prevent some starts. A deterministic timing test now covers gaps of 130, 250, 320 and 450 ms. New edits 160–370 ms apart wait 380 ms. Other edits retain the 220 ms delay. This may add 160 ms after the last character in that typing range. Submit bypasses the wait. Exact repeats in the same rounded area use the five-minute in-memory cache. Prefix suggestions remain selectable. The main map screen had 15 builds in the baseline rapid-typing interval including the final reset, versus none during that query in the trial. Search updates now rebuild the search panel alone.

## Implementation and maintenance

- `lib/features/map_preview.dart` isolates search state updates from the map, adjusts typing delay, uses a short tile fade and shows a thin loading indicator only after network tile work has been pending for 500 ms. Successful tiles remain visible. Previously loaded zoom levels can remain behind new ones while they load, where flutter_map has matching coverage.
- `lib/services/map_client.dart` keeps up to six active tile slots, at most four starts per rolling 200 ms and ten per second. It leaves search on its own queue. A search tries once more only for transient failures. Tiles permit two retries including the standard-resolution fallback for the same geographic extent. Access denial and exhausted allowances do not trigger automatic retries. Retry-After is honored on rate or access responses. A shared cooldown preserves the reason across the two queues.
- Failures distinguish transport reachability, TLS, timeouts, HTTP 5xx, key rejection, forbidden access, explicit quota exhaustion, HTTP 429, local budget exhaustion, a malformed response and genuine empty results. Unqualified 403 responses are treated as denied access. A bare 429 alone does not prove the daily allowance was exhausted. No raw error body is shown.
- `lib/services/map_diagnostics.dart` is opt-in using `--dart-define=GUARDME_MAP_DIAGNOSTICS=true`. Filter Flutter log lines for `GMPerf`. Start events give anonymous tile ID (0 for search), retry index, queue ms, occupied tile slots and cumulative estimated credits. End events give status or failure category, elapsed ms and response size on success. Disk events report freshness and lookup ms. Device logging may drop lines. The test-only scenario runner was removed. Normal builds have no diagnostic panel or automated movement.
- `test/map_test.dart` adds request windows, adaptive typing, socket failures, cooldown, empty and invalid responses, HTTP 401/403/429/503/504 and cross-queue tests. `test/map_revisit_test.dart` checks every visible tile after a warmed pan, zoom and return. No new package was added. No changes to the emergency implementation, native triggers, history or Part 4C.3.

## Cost and provider limits

The target remains **₱0**. No plan changes, keys, accounts or billing were created. A working Geoapify key was used for public searches and foreground map views. A working key does not establish the account's billing state or remaining balance. No authenticated billing dashboard was available to this run. The following are published plan limits, not a reading of the user's balance.

- [Geoapify Free](https://www.geoapify.com/get-started-with-maps-api/) includes 3,000 credits a day across all free projects in the account. [Keys within a project](https://myprojects.geoapify.com/help/api-keys/) share its allowance. Devices using those keys draw from the same pool. The free plan is never charged or automatically upgraded. Usage across devices is visible in [MyProjects](https://myprojects.geoapify.com/).
- [Tile and search costs](https://www.geoapify.com/pricing-details/) are 0.25 credit per tile request and 1 credit per autocomplete request. With no other use this is 12,000 tiles or 3,000 autocomplete calls per day. One destination can cost multiple calls. Local hits cost no provider requests. The app counts attempted calls including canceled transfers, conditional requests and retries conservatively. It cannot tell how the server bills each canceled transfer.
- [Published rates](https://www.geoapify.com/pricing/) are 5 requests per second on Free with a fourfold allowance for tiles, or 20 tiles/s for tile-only traffic. GuardME limits one process to 10 tile starts and 2 autocomplete starts per second, using 4.5 credits/s at most by that model. There is no cross-device coordination. Excess rate can return HTTP 429. The daily quota is soft. Repeated excess can result in a request to upgrade and eventually blocking if ignored. GuardME does not depend on overages.
- [Geoapify confirms daily renewal](https://www.geoapify.com/free-maps-api/). I could not verify a published reset hour in Philippine time. The app's separate 2,500 credit guard uses a UTC day, rolling over at 08:00 Manila time. It resets on process restart, so it cannot enforce an account-wide cap.
- [HeiGIT](https://api.heigit.org/) provides the free Standard key. The published [Standard plan table](https://staging.openrouteservice.org/plans/) lists Directions at 2,000 per day and 40/minute. The [quota FAQ](https://giscience.github.io/openrouteservice/v9.10.0/frequently-asked-questions) describes a 24-hour window from first use. The current [account plans page](https://account.heigit.org/info/plans) is dynamically rendered and the signed-in quota was not available. Reconfirm there before integration. The [official migration notice](https://ask.openrouteservice.org/t/deprecating-api-openrouteservice-org-in-favour-of-api-heigit-org/7912) specifies `https://api.heigit.org/openrouteservice/v2/directions/{profile}`. The old api.openrouteservice.org endpoint is deprecated. No routing API was called or integrated.

## Free alternatives considered

No provider change or comparative live trial was authorized. I reviewed the service terms. Both alternatives offer global raster maps using OSM, which includes Philippine coverage. Philippine street detail and responsiveness on the Vivo remain unverified for both. They can use flutter_map without a native map engine. No evidence supports promising either will be faster.

| Provider | Free usage and rate | Client caching and mobile compatibility | Attribution |
|---|---|---|---|
| Geoapify | 3,000 credits/day shared. 20 tiles/s tile-only. See measured timings above. | [Raster tiles and caching](https://www.geoapify.com/map-tiles/), including mobile use. Already integrated. | Linked Geoapify, OpenMapTiles and OpenStreetMap credits. |
| Stadia Maps | [200,000 credits/month](https://stadiamaps.com/pricing/) for noncommercial use, 1 per standard raster tile. No fixed daily allocation or numeric production rate verified. [Service limits](https://docs.stadiamaps.com/limits/) allow throttling. | [Mobile use and local caching](https://stadiamaps.com/terms-of-service/) per HTTP headers or 7 days if absent. Suitable for qualifying noncommercial thesis work. | [Alidade Smooth](https://docs.stadiamaps.com/attribution/) requires Stadia Maps, OpenMapTiles and OpenStreetMap links. |
| MapTiler Cloud | [Free, noncommercial](https://www.maptiler.com/cloud/pricing/), 100,000 API request units/month, four per 512 px raster tile or 25,000 such tiles if used alone. No fixed daily allocation or numeric tile rate verified. Service pauses at the limit. | [Temporary personal device cache](https://www.maptiler.com/terms/cloud/) allowed. Would need a new project, key and style and mobile tests. | [Required credit text and linked logo on Free](https://docs.maptiler.com/guides/map-design/attribution/add-attribution/). |

Stay with Geoapify for Part 5B. Consider a controlled alternative trial only after approval if sustained cold-load issues continue. Do not bulk-download tiles.

## Final release verification

The comparison timings above describe the optimization trial. Instant display could leave a previously loaded image blank on return. A temporary instant-display control reproduced a null RawImage in the widget test. The shipped version starts at 95% opacity and fades for 32 ms to defer tile pruning. It passed the same test with warmed synthetic images, two Cebu centers, zoom 16 → 17 → 16 and 300 ms between steps. The final device checks verified coverage without repeating the full stopwatch benchmark.

Flutter analysis found no issues. All 144 tests passed, including emergency regressions with simulated dependencies. No live emergency was triggered. The normal release APK was installed in place on the Vivo with diagnostics off. It was 55,409,411 bytes, up 16,384 bytes. Android reported a cold start of 2,190 ms. One memory sample after panning showed 153,333 KiB PSS.

- Initial GPS accuracy was ±16 m. Ayala Center Cebu returned an empty result. Rizal Park returned five suggestions, including two named Rizal Park. Selecting Rizal Park Flag Pole opened the Manila destination.
- A fresh Manila pan still had a visible gap about four seconds later. A screenshot check flagged 42 sample regions of 60 px each with at least 23 of 36 samples gray. This is a visual proxy, not a count of missing tiles. The gap cleared after zooming. Two zoom returns showed complete coverage.
- Clearing the destination and recentering restored the location marker with ±14 m reported accuracy. The same check flagged zero gray regions.

The owner confirmed that all physical Vivo checks passed on 22 December 2026 and accepted the remaining limitations for the thesis. See the [acceptance record](GuardME_Part5B_Report.md#vivo-acceptance-record). Retain Geoapify and the current settings. Part 5C remains on hold until a separate implementation prompt and explicit approval.
