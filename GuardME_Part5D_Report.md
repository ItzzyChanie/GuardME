# GuardME Part 5D | Implementation and feasibility checkpoint

**Latest update** — The [nationwide distribution assessment](GuardME_Part5D_Distribution.md) measures regional processing and compares deployment options. The [regional OSM pilot](GuardME_Part5D_Regions.md) supersedes the initial failed corridor extraction results below. It includes seven packaged sections, route-length measurements, release verification and the remaining physical validation limits.

23 December 2026 · Based on `b470e581addde3fa7a64bf7835954b3a145ba686` · Accepted by the owner

**Decision** Keep ordinary directions available nationwide. The pilot supports collecting provider road descriptors and mapped establishments. It does not establish the evidence needed for an Environmental Safety Score. No weights, ranking, safety classifications, live crowd estimates, emergency changes or final recommendation sheet are included. The owner accepted the documented limitations and authorized Part 5E. Recovery tag `part-5d-accepted` identifies the baseline for that work. Earlier checkpoint notes reflect their dates.

## Online and offline behavior

GuardME checks Android's validated connection when Map opens or resumes and every five seconds while the map is active. Provider outages can still occur while Android reports a connection. Online use includes destination search, directions, nearby searches and environmental observations where data is available.

* Offline, Recenter still requests location. A usable fix allows the heading marker to respond to compass readings. The dot is the fallback when heading is unavailable. A preview fix expires and can be refreshed with Recenter. Active navigation uses foreground GPS updates.
* The last loaded route and its alternatives remain in app memory across tab changes. Tap **Show last route** to review it. Navigation requires an explicit start and a suitable GPS fix near the route start. Clearing the destination, ending navigation or terminating the app discards the route. A loaded route can be out of date. Offline mode blocks new destination searches, mode changes, new routes and recalculation.
* Nearby reuses up to 16 pages in memory, matching the group, radius and a search center less than 100 m away for 15 minutes. Expired results already on screen may remain visible with a warning. A cache miss does not establish that no facilities exist. The map can display tiles still available through Flutter's image cache or the provider's valid tile cache. Missing areas and zoom levels can be blank.
* Map connectivity does not gate the existing emergency flow. Actual SMS delivery depends on cellular service, device settings and permissions. No SMS was sent during verification.
* Full offline maps, route calculation and new facility discovery remain future work. There is no regional download manager or persistent route history.

### Verification of the offline changes

Flutter analysis reported no issues and all 206 Flutter tests passed. Controlled tests simulated loss of connectivity during a mode change, restored the preview and cached facilities across tabs, injected GPS and compass updates, checked disabled recalculation and restored it after reconnecting. Tile tests used a controlled cache. The facility test verified expiry and counted transport requests. Emergency tests used simulated dispatch.

The release APK is 56,683,811 bytes with SHA-256 `4ccf6aaa3e1a09660d0fe8eb2fb036e3b2085e9ab7153446f592b35d62fc662d`. The authorized retry installed the update on the Vivo V2061 with existing data retained. The installed APK checksum matched. A live Map center search returned schools, convenience stores, pharmacies and a supermarket. Switching to Assistance and back restored the public results without another search. The map displayed a facility marker and a last location fix. Physical verification of actual network loss, offline tile coverage, compass accuracy and reconnection remains pending. The device stayed connected throughout this check.

## Map experience

Open Map and tap the hospital icon at upper left. Choose Assistance or Public places, then My GPS, Map center (pan first), or Destination if selected. View map returns to the pins. Select a list row or marker to see details and explicitly request Preview directions. This replaces the destination and resets any manual start. Select the mode, optionally pin the start and choose an alternative as in 5C. Start navigation remains a separate decision. While navigating the facility controls are hidden.

* Assistance includes police, fire stations, hospitals, clinics/practices, name-supported barangay halls and mapped ambulance or rescue bases. Clinics may be specialist practices. A health center or police desk must have a supported provider category. A generic government office alone is insufficient. Separate public results include pharmacies, convenience stores, malls, supermarkets, schools, colleges and universities. No verified complete national directory was incorporated.
* Each search takes up to 20 candidates within 1 km. Try 3 km expands explicitly. Results can be clipped or incomplete, especially when offices or clinics fill the first page. Filtering is local to that page. The map shows at most eight pins spaced at least 45 m apart. More may overlap when zoomed out. The list remains available. Distances use the actual search center, including a reused center. Only a route preview provides travel distance.
* Where supplied, the detail view shows published name, address, phone and hours. It does not verify availability, an accessible entrance, staff, current opening, safe conditions or response time. No automatic calls, navigation, SOS or emergency SMS.

## Data flow and changed files

```mermaid
flowchart TD
  M[Map and destination] --> R[5C route requests and local budgets]
  R --> O[HeiGIT walking or driving with selected extras]
  R --> G[Geoapify motorcycle with existing details]
  O --> C[RoadRoute candidates]
  G --> C
  C --> N[Preview and user-started navigation]
  C --> E[Deferred selected-route observations]
  E --> P[Shared Places cache and in-flight requests]
  M --> F[Nearby filters and information]
  F --> P
  P --> Q[Geoapify Places v2]
  F -->|Explicit preview| R
  X[Small public pilot corridors only] --> Y[Offline OSM research matcher]
```

* `lib/features/map_preview.dart` integrates markers, the search sheet, route handoff and a small data-availability line. `lib/features/nearby.dart` owns the sheet, list, marker icons and detail view. Existing navigation, typography, colors, header and bottom tabs are retained.
* `lib/services/map_client.dart` extends the shared queue, bounds Places responses and separates Places backoff. `lib/services/facilities.dart` handles categories, input validation, stable IDs, nearby duplicate suppression, sorting, expiry and request sharing.
* `lib/services/routing.dart` and `route_model.dart` retain optional provider ranges, OSM dataset date when returned, and acquisition time. Existing motorcycle expressway and toll guards and endpoint checks still apply. ORS adds surface, waytype, waycategory and driving roadaccessrestrictions on first attempts. A 400 explicitly referencing extra_info or the existing transient retry can fall back to plain directions. Extras travel with the route so they may increase response size and latency. No controlled A/B latency claim is made.
* `lib/services/environment.dart` builds edge observations after an 800 ms selection delay. Route identity includes the existing route object, trip, provider, mode, geometry and candidate ID (IDs repeat across trips). Edge index plus cumulative offsets give length. Ranges cover start-inclusive, end-exclusive edges. Conflicting ranges become ambiguous. Absent values, zero ORS codes and unknowns provide no positive evidence. Explicit false values are distinct. The model separates missing, negative, stale, ambiguous, failed and outside-sample states. Physical verification dates remain null. Sun elevation uses device UTC time and midpoint coordinates with an approximate fractional-year equation. It is neither measured illumination nor a twilight safety classification.
* Automatic context is deliberately sparse. At most one 1 km disk at the distance midpoint per settled selected route, with two sequential category requests. Mapped proximity uses the nearer edge endpoint within 500 m for assistance or 150 m for public context, only for edges inside the disk. This may miss the middle of long edges. Disk coverage does not mean an exhaustive survey. Selecting another alternative or mode invalidates old results. In-flight shared lookups may finish and populate the cache. Disposal aborts them. No GPS-tick polling or map-open environmental calls. Routes above 25,000 vertices skip analysis. No safety inference follows from a gap.
* `tool/part5d_pilot.py` reproduces the public reference requests with rounded pins, skips cached files and stops on provider denial. It uses the local keys without printing them. `lib/services/road_evidence.dart`, `tool/part5d_extract.py` and `tool/part5d_replay.dart` are research components. The extractor only uses six named public pilot files under ignored build storage. It stops on failure. No raw routes, API configuration or data extracts belong in source control. Replay with `flutter test --no-pub -r expanded tool/part5d_replay.dart` while those private inputs exist. Runs without a given input skip it. `test/part5d_test.dart` and `test/routing_test.dart` cover the new paths. No new Flutter, Android or paid dependency. Python standard library is used only for local research.

## Geographic pilot

Remote point-to-point samples, one first-returned geometry per row. Public coordinates in latitude, longitude order. The environments are sampling descriptions, not independently surveyed land-use classes. Manila and Baguio include pedestrian routing, Cebu is an urban hospital trip, Davao an urban medical-center trip, Los Baños a provincial neighborhood sample and Janlud, Bohol a rural sample. Use the pilot only to assess collection feasibility.

|Area and mode|Requested start → destination|Geometry m|Surface reported / missing|Type or class|Access descriptor|Route bytes / ms|
|---|---|---:|---|---|---|---:|
|Manila walk|14.5846,120.9823 → 14.5856,120.9883|904|37.6% / 62.4%|100% type|—|12129 / 2239|
|Manila walk to mapped clinic|same → 14.579730,120.982410|705|62.8% / 37.2%|100% type|—|11106 / 1898|
|Cebu drive to hospital|10.3096,123.8953 → 10.314994,123.899627|1812|95.6% / 4.4%|100% type|2.4% nonzero restriction|11230 / 1521|
|Davao motorcycle to hospital|7.0656,125.6083 → 7.065114,125.605387|731|100% / 0%|100% class|100% traversability|5531 / 18776|
|Baguio walk|16.4121,120.5955 → 16.4131,120.6015|1120|73.6% / 26.4%|100% type|—|11969 / 2597|
|Los Baños drive|14.1665,121.2403 → 14.1675,121.2463|965|76.8% / 23.2%|100% type|0% nonzero restriction|3384 / 1187|
|Janlud motorcycle, rejected pin|9.795,124.115 → 9.796,124.121|873|100% / 0%|100% class|100% traversability|2665 / 846|

Coverage is the sum of geometry edge lengths carrying a usable provider value divided by total geometry length. Provider ranges eliminate a nearest-road guess for these fields. They do not prove ground truth. The Bohol pin failed the accepted 100 m endpoint guard. Its figures come from replay using returned endpoints solely to inspect the raw geometry. Davao's successful research response exceeded the app's 10 s per-attempt deadline. A successful remote sample does not guarantee a usable device trip.

[ORS way type 7](https://giscience.github.io/openrouteservice/v9.10.0/api-reference/endpoints/directions/extra-info/waytype) groups footways, pedestrian streets and crossings. The provider's own length summaries show 33.45% in Manila, 40.90% on the Manila clinic walk and 68.33% in Baguio. Baguio also has 3.96% steps. These shares cannot isolate sidewalks or prove accessibility. Both car routes contained only road and street types.

The hosted [ORS extra-info matrix](https://giscience.github.io/openrouteservice/api-reference/endpoints/directions/extra-info/) and live responses support the selected fields. Zero access flags are inconclusive about independently mapped access. Suitability is provider-specific, steepness is optional and neither establishes safety. Walking trail difficulty, green, noise and shadow are outside this pilot. No dependency on hosted OSM way IDs, a self-hosted profile or motorway access inference. [Geoapify route details](https://apidocs.geoapify.com/docs/routing/) returned step ranges, names, lane counts, speed limits, surface, class, traversability and structure flags in the Manila probe. These may include provider defaults. Traversability does not establish Philippine motorcycle legality, connected onward paths, lane availability or actual posted limits.

### Nearby results

One 1 km search per group around the listed **start** in the research harness. These measure discovery at reference points, not continuous corridor coverage. Each cell shows usable records, response bytes and elapsed milliseconds including connection setup. The final column measures compact UTF-8 JSON for normalized facility fields only, assistance then public, excluding cache and Dart object overhead.

|Area|Assistance count / B / ms|Public count / B / ms|Compact B|
|---|---|---|---|
|Manila|12 / 30093 / 20393|20 / 28253 / 1093|3509 / 5135|
|Cebu|17 / 30128 / 1696|20 / 25570 / 19185|5059 / 4772|
|Davao|7 / 27999 / 1806|20 / 27482 / 1869|2092 / 5293|
|Baguio|15 / 30476 / 19605|20 / 28140 / 19157|4364 / 5529|
|Los Baños|11 / 17656 / 20013|20 / 25895 / 4515|3377 / 5322|
|Janlud|0 / 5808 / 19812|1 / 1543 / 1157|2 / 265|

Janlud returned four administrative records without a qualifying assistance match. This gives no basis for claiming a lack of services. Several research calls took longer than the original seven-second Places deadline. A later run completed the previously failed Los Baños public search. Treat these as failure risks. Successful timings exclude earlier failed attempts. Elapsed times include local networking and vary substantially. The pilot did not measure server-only time. Windows Flutter test replay measured route normalization from 162 to 16,216 µs and per-page parsing from 301 to 336,184 µs including a cold outlier during a concurrent release build. These are individual observations from two runs, not Vivo benchmarks.

### Lighting, accessibility and matching

Public Overpass produced no usable extract. Germany returned timeouts and gateway errors on the initial and limited repeat checks. Private.coffee returned connection or JSON failures. A third research endpoint failed on its first connection and stopped. No usable sample exists for lit, lamps, sidewalk, crossing nodes, independent pedestrian continuity, foot restrictions, raw motorcycle tags, network connectivity, association accuracy or ambiguous length frequency in **any** pilot area. These metrics are unmeasured, not zero. No physical road, level, lamp or facility validation was performed by the developer.

The offline matcher rejects incomplete or capped extracts. It requires both edge endpoints within 8 m of the same aligned way part, absolute direction cosine at least 0.94 and length at least 2 m. Multiple plausible ways, nonzero layers and bridge or tunnel evidence are withheld. One remaining candidate is provisional. Complex intersections, unmapped levels, split edges and parallel ways require field checks. This bounded scan is for short extracts. A grid of local way extents would be appropriate before scaling. No nearest-road attributes are silently applied to live routes.

[OSM lighting](https://wiki.openstreetmap.org/wiki/Key:lit) may be explicitly yes, no, partial or time-dependent. Lamp nodes are infrastructure only. Side-specific [sidewalk tags](https://wiki.openstreetmap.org/wiki/Key:sidewalk), separate footways, crossings and foot access should stay distinct. A separate sidewalk is not proof of continuity. Road surface and type are context. Public establishments, hours and commercial land use could indicate mapped amenities. None provides pedestrian counts, live activity or current service.

## Free plans, privacy and alternatives

* [Geoapify pricing](https://www.geoapify.com/pricing/), [credit table](https://www.geoapify.com/pricing-details/), [Places categories and storage](https://apidocs.geoapify.com/docs/places/), [terms](https://www.geoapify.com/terms-and-conditions/) and [routing surcharges](https://apidocs.geoapify.com/docs/routing/) support the existing Free plan. Budget for 3,000 shared credits daily, five standard requests/s, 0.25 credit/tile, one per autocomplete and one per Places page up to 20. Each short motorcycle request uses four credits including two avoids and one route_details premium, plus one per full 500 km. No new motorcycle detail option. The map retains Geoapify and OpenStreetMap links and OpenMapTiles credit.
* [HeiGIT rate guidance](https://ask.openrouteservice.org/t/rate-limit-exceeded-how-does-it-work/5067) gives 2,000 Directions starts per day and 40/minute on Standard. [HeiGIT endpoint migration](https://heigit.org/changes-in-the-openrouteservice-universe/) and [result licensing discussion](https://ask.openrouteservice.org/t/free-plan-in-an-app-with-a-paid-tier-license-cc-by-sa-4-0-personal-data-and-attribution-questions/8079/) inform this pilot. Retain HeiGIT attribution and treat shared results as CC BY-SA 4.0 where applicable. The current full terms page and account-specific balances were not independently retrievable. No new persistent routing store or public redistribution. Confirm the dashboard and terms before scaling.
* The 5C guards remain 2,500 local Geoapify credits per UTC day and 1,800 ORS requests per rolling day with 35/minute. Places has its own 80-start daily sublimit per shared process budget, search spacing 500 ms, 25-second network timeout with a separate 22-second connection deadline, 256 KiB decoded response cap, no automatic retry and a separate denial cooldown honoring Retry-After. Process restart resets local budgets. Shared account totals and concurrent devices can still exhaust allowances. Stagger testers and check the account dashboard.
* Example daily session per tester assuming 160 tiles, eight autocomplete attempts, two short motorcycle requests, four explicit Places calls, six uncached route samples at two calls each, and four ORS attempts gives **72 Geoapify credits and four ORS calls**. Ten testers at one session each use 720 and 40. Twenty testers at two sessions each use 2,880 and 160, too little Geoapify headroom for retries or extra panning. The remote probes attempted up to 17 Places pages, five motorcycle calls and seven ORS calls, at most 37 Geoapify credits before device traffic. Network failures may never reach billing counters.
* Places storage is permitted. Use a configurable 16-page session cache, up to 20 normalized records/page, 15-minute expiry checked on lookup, oldest-first eviction, five-second refresh guard, less than 100 m reuse within matching group and radius. Invalid responses never enter the cache. Invalid rows are dropped and marked incomplete. The current UI can retain an older displayed sample with a stale warning. This avoids SQLite, extra plugins and an on-disk location trail. The route cache stays at the accepted short lifetime. Release app adds zero persistent environmental cache bytes. Research snapshots are separate ignored local files.
* GPS, selected center or destination queries transmit a search point to Geoapify. A selected route may send one midpoint to Geoapify even if HeiGIT calculated it. The map and route providers continue receiving tile or trip coordinates. Only public study corridors were used with research endpoints. No SMS text, contacts, history or tracked pedestrians were used. Existing encrypted location storage is unchanged. Keep guardme.local.json, the APK, raw research responses and build logs private. Embedded keys are extractable.
* [Overpass Germany](https://dev.overpass-api.de/overpass-doc/en/preface/commons.html) identifies public app backend reliance as problematic. Its indicative ceiling is about 10,000 calls and 1 GB/day. [Community guidance](https://wiki.openstreetmap.org/wiki/Overpass_API) aggregates across users and recommends staying below 100 requests and 10 MB/day for regular use. [Private.coffee](https://overpass.private.coffee/) asks for fair serial use, meaningful identification, no personal data and preferably POST. The community directory lists VK Maps as open to projects. No public endpoint is used as the app backend. The pilot attempted 10 German, six Private.coffee and one VK query. Serial requests used public geometries, 18 m corridor, maximum 120 vertices, 3 km, 500 elements, 12 s server timeout, 32 MiB server memory and about 1.5 MB client read limit. A failure or truncated extract provides no evidence. [OSM attribution and ODbL](https://www.openstreetmap.org/copyright) apply to extracts. Credit contributors and review share-alike obligations before distributing a derived database.

|Approach|Availability and completeness|Resources, performance and updates|Terms and cost|
|---|---|---|---|
|Selected provider routes plus Places|On demand nationwide where mapped, weak on lighting and sidewalks|Low setup, local indexed ranges, bounded RAM, provider updates and variable network|Existing free quotas and attribution, ₱0 within limits|
|Research Overpass|OSM tags where mapped, no guaranteed availability|Small isolated extracts, variable delay, local scan, query-time snapshots|Fair use and ODbL, ₱0, excluded from runtime|
|Segmented OSM files|Potential nationwide coverage only with a maintained package index, inherits gaps|Clip small authorized regions, gzip tagged ways and nodes by grid, index by cell, cap phone storage and update by version. Higher preparation effort, fast local lookups|[Geofabrik Philippines](https://download.geofabrik.de/asia/philippines/) offers country data. No national download or processing. No static host with approved budget and distribution terms selected|
|Local surveys and licensed directories|Useful calibration and independent checks, geographically sparse|Small packages and manual refresh, point lookup needs little storage|Check reuse permissions and dates first. No hosting or purchases authorized|

No new accounts, subscriptions, billing, paid infrastructure, services or recurring commitments. Expected recurring cost is ₱0 within the stated free limits.

## Verification and acceptance checklist

Final verification used Flutter 3.41.5, Dart 3.11.3, the existing lockfile and one test worker. Static analysis found no issues. **194/194 Flutter tests passed**, including the 176 previously accepted cases. The separate offline replay passed. Git diff whitespace checks passed. The key file, response files under build/ and APK remain ignored. No changes to emergency or native source files.

The release grew from 56,245,671 to 56,377,643 bytes (+131,972 bytes, about 0.23%). ADB installed it in place on the V2061. The installed base APK SHA-256 matched the local file `3b048503aa9740258b19351bf8b8e3303733a3e9e083e24dd3cb6a54c0db162b`. During map/route testing one Android snapshot showed 149,902 kB process PSS, 263,540 kB RSS and 3.1% process CPU. No comparable Part 5C baseline was captured. This cannot isolate feature overhead or predict battery use. No controlled battery measurement.

The initial seven-second search deadline produced three real timeouts on the Vivo. The final build isolates Places from the original map transport, with a 22-second connection and 25-second request deadline. The revised GPS assistance search returned clinic, fire and police categories. Six visible marker controls matched result names. Opening a clinic marker showed straight-line distance, missing contact and hours, a qualification about availability and explicit preview. Marker coordinates were not independently ground surveyed.

On the installed release, Preview directions to the selected clinic produced walking, motorcycle and driving route choices. Each reached Start navigation, displayed surface coverage and confirmed a completed midpoint area sample. The motorcycle warning remained visible. A public destination search reported a connection error. A subsequent Map center search returned schools, convenience stores, pharmacies and supermarkets. Retrying Destination also succeeded and included a shopping mall. No personal location or facility name from the Vivo was saved in this report. Physical movement, route accuracy, background behavior, quota exhaustion and actual cache hit counts on the Vivo remain unverified. Rate, expiry, overlap and stale-response behavior were tested with controlled data. No navigation session or emergency activation was initiated.

The six unchanged Part 5C native check programs were rerun from the existing compiled classes. All passed, covering standby timing, SMS receipts, 11 shake boundaries, SOS gating, Quick Settings and the launcher widget. No physical SOS, SMS, emergency call, countdown or production dispatch was triggered. The tests exercise simulated decisions and mocked transport. They do not certify carrier delivery or every real road.

For owner acceptance on the Vivo V2061, record the build, date, permission state, approximate area, network, expected result and observed result. Keep private coordinates, phone numbers and personal screenshots out of reports.

- [ ] Open Map with location allowed and denied. Confirm the header, bottom tabs, tiles, credits, zoom, pan, autocomplete, GPS and recenter remain usable. Opening the map alone should not search Places.
- [ ] Open Nearby facilities. Compare My GPS and Map center after panning over 100 m. Select a destination and search around Destination. Check the returned center, 1 km limit, 3 km expansion and explicit Refresh.
- [ ] Switch Assistance and Public places. Check icon, group and category for police, fire, clinic or hospital, government hall and pharmacy where mapped. Verify a generic government office is not labeled a barangay hall. Confirm missing names, hours, address and phone are handled without invented facts.
- [ ] Check a dense area, filter a category, use View map, compare up to eight visible pins against the list and check an actual entrance. Verify duplicate suppression, empty or incomplete results, older results after a failed refresh, and Clear pins.
- [ ] Open a marker and a row. Compare straight-line distance with the subsequent route distance. Dismiss details without changing navigation. Preview directions to a selected facility, switch walking, driving and motorcycle, select an alternative and a pinned start, then return to GPS. Verify no automatic navigation, calls or SOS.
- [ ] Start navigation only when safe. Check the arrow, compass, heading-up and north-up, instructions, progress, travel duration, deviation and arrival on a permitted route. Have a passenger operate the phone during motorized testing. Check motorcycle exclusions and local signs.
- [ ] Change modes quickly. Confirm the selected route remains visible and navigation can start during a slow area lookup. Check the surface coverage line follows the selected route. Test loss of connectivity during a preview and after obtaining a route. Restore connectivity and retry once.
- [ ] Compare repeated searches within 100 m against a moved center. Confirm expiry at 15 minutes, manual refresh after five seconds and re-fetch after leaving the map. Use mocked 429, quota and oversized responses for denial tests. Do not consume a real quota to force failures.
- [ ] Check emergency screens, contacts, history, analytics, Test Mode, background protection and configured shortcuts without dispatching. Do not invoke live triggers. Confirm any protection state after the APK upgrade.
- [ ] For an independent local survey, sample clearly identifiable junction-to-junction edges on at least one main street, residential street and footpath. Record direction, level, access signs, sidewalk side and continuity, lamps mapped versus seen operating after dark, crossings, and public entrance coordinates with permission. Mark unseen conditions unknown. Compare the same dated segment IDs against the provider observations. Report correct, incorrect, ambiguous and unobserved lengths separately. Avoid collecting pedestrian images or identities.

## Part 5E research recommendations

The pilot justifies further testing of surface and mode-specific road type as infrastructure descriptions. It cannot establish a causal relationship with personal safety. Walking needs independent path, sidewalk, access, crossing and night-lighting evidence. Driving needs relevant vehicle restrictions and connected road geometry. Motorcycle analysis must keep the conservative route guard and treat local restrictions as unresolved until checked. Keep facility context separate from actual response availability. Daylight calculations should be re-evaluated at expected passage time, particularly near dawn and dusk.

For a future validation experiment compare 70%, 80% and 90% usable-length requirements per applicable factor against independent correct-match rates, geography and unpublishable-route counts. Test how a single long gap changes conclusions. Exclude stale, failed, ambiguous, out-of-area and absent evidence from supported length while retaining the entire relevant denominator. Consider withholding any night assessment with material lighting gaps. Do not infer darkness, sidewalk absence, permissive access or live crowds from missing tags. These are research proposals only. Part 5E requires separate approval.

## Follow-up after the owner's first Vivo test

The owner reported that the first build worked, requested quicker nearby lookups and observed occasional excessive arrow rotation, including west while the phone pointed north. The first build's timing, device evidence and APK fingerprint above describe the original installation.

### Changes

* Switching groups now restores a fresh cached page for the last search area and radius immediately if one exists. Refresh keeps existing rows accessible and labels them as earlier results. Changing groups invalidates the old sheet request so a delayed response cannot replace the new selection. No speculative requests are made for switching groups.
* The two existing route context pages can overlap after 500 ms while still using the shared rate and daily guards. The server can still take time to answer the first uncached request. The dedicated Places client keeps idle connections eligible for reuse for up to two minutes, subject to the network and server. Timeouts are unchanged. No new provider requests are needed for a cache hit.
* The original display projection uses the screen's top direction. The heading-up camera now applies the final reading after the 240 ms throttle window when following. It previously could drop that reading if the phone stopped turning. Native compass handling checks the fused rotation against a contemporaneous gravity and magnetic estimate when both are available. A disagreement above 45° or an unstable near-vertical projection suppresses the direction until a usable reading returns. A single change over 55° after a recent reading is held for confirmation. There is no constant rotation correction. GPS course remains separate.
* Additional files are `NavigationCompass.kt`, `CompassHeading.kt` and `test/native/CompassHeadingCheck.kt`. The native checks exercise 32 direction and display combinations, near-vertical tilt, wraparound, conflicting bearings, isolated spikes and confirmed turns. Sensor checks follow [Android's position sensor conventions](https://developer.android.com/develop/sensors-and-location/sensors/sensors_position). The two estimates share magnetic inputs. Agreement cannot prove absolute north.

### Remaining validation and proposed resolutions

|Unknown|Proposed check|
|---|---|
|Absolute heading on the Vivo and the original westward error|At a stationary outdoor spot away from metal and magnetic accessories, use a known surveyed direction or independently referenced landmark. Hold the screen near flat and point its top successively north, east, south and west. In north-up check the arrow. In heading-up check the rotating north indicator and upward arrow. Repeat a rapid turn and hold for two seconds. Record persistent error, direction, tilt and mode. A dot indicates a withheld heading.|
|Real speed under weak signals|Compare time to first visible result on Wi-Fi and mobile data with the same center and category, separating first search, cached return, explicit refresh and GPS acquisition. Report median and slowest calls without logging coordinates.|
|Lighting, sidewalks, crossings and motorcycle access|Obtain permitted small, dated OSM extracts or authorized local observations, run the existing research matcher, and audit missing tags on foot. No live dependency on public Overpass.|
|Road association correctness and continuity|Survey independent junction-to-junction samples, paired parallel and stacked roads, bridges and underpasses. Compare known road IDs and levels. Withhold ambiguous edges and measure correct and unmatched lengths separately.|
|Official facility status and completeness|Check representative names, locations, entrances, phone and hours with licensed LGU and health directories or direct observations. A nearby pin alone establishes none of these.|
|Broader deployment, battery and cost|Repeat the same route with fixed brightness and duration across builds. Compare CPU, PSS, battery change and account usage with staggered testers. Confirm current account-specific terms before scaling.|

### Follow-up verification

* Flutter analysis found no issues. All 196 Flutter tests and the new standalone Kotlin compass checks passed. New tests cover cached group return during refresh, an unfinished assistance call while public results become available, and camera alignment after the sensor settles.
* A Windows Flutter test used saved Manila responses with a simulated 1,500 ms network wait per page. Two sequential pages took 3,091 ms and the overlapping version took 2,016 ms, about 35% less in this one controlled comparison. Each made two mock requests. The next 100 cached public lookups made no further requests. This measures route-context scheduling, not an improvement in mobile network latency.
* The replacement release is 56,377,643 bytes. ADB installed it on the Vivo V2061 and the installed SHA-256 matched `b1d03f04c8c1238fb1a7995b8e2cc09208b34f4cacae5847a51ab0de0fa07adc`. The first live Map center public search encountered a connection failure. An explicit retry returned schools, convenience stores, pharmacies and supermarkets. Switching to Assistance and back restored those public rows without tapping another search point. The device test did not measure absolute compass accuracy or an uncached speed improvement. No live navigation session or emergency dispatch was initiated in this follow-up.
