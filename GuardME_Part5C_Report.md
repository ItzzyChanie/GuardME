# GuardME Part 5C — Routing and navigation

## Official acceptance · 23 December 2026

The owner approved Part 5C on the physical Vivo V2061 and reported that all manual acceptance tests passed. Part 5C is closed for the current thesis scope. The accepted source is identified by [part-5c-accepted](https://github.com/ItzzyChanie/GuardME/tree/part-5c-accepted) on main. See the [engineering handoff](GuardME_Part5C_Handoff.md) and [reliability measurements](GuardME_Part5C_Reliability.md).

| Owner-tested area | Accepted results |
|---|---|
| Route planning | Walking, driving and motorcycle navigation, alternative route selection and travel-mode switching passed. |
| Position and orientation | Real-time GPS position tracking, directional phone-heading arrow, compass orientation and north-up and heading-up controls passed. |
| Guidance | Maneuver instruction changes, remaining distance and ETA updates, off-route detection and automatic recalculation passed. |
| Session and recovery | Arrival detection, navigation cancellation, network failure handling and API quota protection passed. |

Final regression on 23 December passed Flutter analysis with no issues, all 176 Flutter tests and six native Kotlin check programs. No emergency dispatch or live SMS was performed for finalization. The implementation retains the earlier emergency functions and accepted limitations.

The owner accepted the limitations below, including variable GPS and network performance, shared free quotas and imperfect road-access metadata. Consumer GPS cannot reliably distinguish stacked roads, Skyway, flyovers, tunnels or underground levels. No perfect positioning or legal road-access guarantee is implied. Parts 5D–5G remain unstarted.

## Operation and architecture

Search for a Philippine destination. Selection requests walking directions by default. Switch profiles on the sheet. Long-press a road to pin a different start, or choose Use GPS. Preview shows the provider geometry, mode, total distance and estimate. Tap a route line or scroll the cards sideways and select a card. Fastest means the shortest provider duration among usable results. Equal times select the first result. Fit routes restores the overview. Scroll the sheet vertically on smaller screens. Starting requires a recent GPS fix near the actual road start. Drag to explore, recenter to follow, and use End Navigation to clear. Leaving Map disposes the session. Backgrounding suspends tracking. No lock-screen or voice guidance.

| Changed file | Responsibility |
|---|---|
| lib/services/route_model.dart | Trip, profiles, common provider interface, route geometry, cumulative geometry offsets, distance, seconds, maneuver indexes, road details and selectable alternatives. IDs identify candidates within a response. |
| lib/services/routing.dart | Chooses profile, builds HTTPS requests, disables redirects, aborts obsolete work, parses provider responses and handles limits and errors. |
| lib/services/map_client.dart | Reserves motorcycle credits and spacing in the existing shared Geoapify budget. |
| lib/services/navigation.dart | Foreground progress, next instruction, arrival and deviation decisions. |
| lib/features/navigation_marker.dart and NavigationCompass.kt | Phone orientation, sensor quality checks, marker interpolation and GPS accuracy ring. |
| lib/features/map_preview.dart | Existing Flutter map, GPS lifecycle, markers, polyline hit testing, camera, sheet, attribution, retry and cancellation controls. |
| android/app/src/main/AndroidManifest.xml and android/app/src/main/kotlin/com/example/guardme/MainActivity.kt | ACCESS_NETWORK_STATE and a separate read-only network validation channel polled every five seconds during navigation. No extra service. |
| test/routing_test.dart | Provider, session, lifecycle, quota, progress and error tests. |
| GuardME_Part5C_Report.md | Evidence and owner acceptance procedure. |

No new packages or routing servers. Existing flutter_map, geolocator, latlong2 and HTTP packages remain. No emergency dispatch, SMS contents, history, contacts, location store, background protection, motion triggers, analytics or Test Mode code changes. Navigation uses the existing foreground position provider and never calls dispatch. The final regression checks did not include live simultaneous emergency dispatch. Route data and road attributes remain in memory while on the map. Parts 5D and 5E can evaluate the candidate list by mode once coverage is known. No environmental weighting or ranking was added.

## Provider feasibility

[HeiGIT migration](https://ask.openrouteservice.org/t/deprecating-api-openrouteservice-org-in-favour-of-api-heigit-org/7912) and [restrictions](https://openrouteservice.org/restrictions/) support the current Directions service. GuardME posts longitude/latitude pairs to `https://api.heigit.org/openrouteservice/v2/directions/{profile}/geojson` using an Authorization header. For endpoints within 100 km straight-line distance it requests up to three routes. Longer trips request a single route. The provider can reject a route near the distance limit. A walking probe between Manila landmarks returned three LineStrings with the first at 1,458.9 m. Driving between Makati and Manila returned three with the first at 8,253.3 m. Each successful request used one Directions slot, including alternatives. A walking connection attempt also failed before a successful probe. No guarantee of three routes or of all crossings and turn restrictions being mapped.

[Geoapify routing](https://www.geoapify.com/routing-api/) and [API parameters and pricing](https://apidocs.geoapify.com/docs/routing/) distinguish motorcycle from scooter and moped routing. The existing Free key returned mode motorcycle, GeoJSON MultiLineString, meters, seconds, leg steps, indexed maneuvers and optional road attributes from `GET https://api.geoapify.com/v1/routing`. GuardME sends two latitude/longitude waypoints, mode motorcycle, instruction_details and route_details, and avoids highways and tolls. Recalculation submits a new origin to the same API. No verified multi-alternative parameter for this mode. The live samples each gave one route. No substitution or demo server.

Public Philippine test pairs exercised the provider separately from the app. Distances describe provider output before GuardME screening.

| Corridor | Observation |
|---|---|
| Makati to Manila | 11,224 m, 812.4 s, nine basic instruction steps including EDSA. |
| Quezon City residential | 4,784 m, 602.6 s through Mabait and Maginhawa area. |
| Intramuros small streets | 804 m outbound and 458 m reverse, including service and residential segments. Width and access were not field-verified. |
| Ermita one-way grid | Santa Monica and Pedro Gil direction 667 m, reverse via Padre Faura 1,077 m. Asymmetry supports directional routing but cannot prove legal compliance. |
| EDSA corridor | 13,622 m with avoidance. A separate busway-area probe failed to connect. Restricted lane handling remains unverified. |
| South Luzon Expressway corridor | Default motorcycle 14,134 m in 788 s. Scooter 14,994 m in 1,428 s. Motorcycle with both avoids 14,994 m in 1,382 s. Even the last response named South Luzon Expressway on an untolled route. Some attempts needed a later probe after transport failures. |

**Motorcycle limitation.** [DOTC Order 2007-38](https://elibrary.judiciary.gov.ph/thebookshelf/showdocs/10/45210) specifies a 400 cc minimum and other conditions for covered facilities. The routing interface offers no verified engine displacement enforcement. Avoidance is a preference. GuardME withholds routes flagged as toll or motorway, matching known expressway names and codes, or lacking road classifications throughout. The screen can reject legal frontage roads and miss unsigned, untagged or newly restricted segments. Check local signs, operator rules, vehicle eligibility and legal access independently. Coverage outside these samples, road widths, restricted lanes and temporary changes remain unverified. No claim of guaranteed access. The dedicated profile is usable for supervised testing with these limits.

## Free plans and privacy

| Operation | Published cost or limit |
|---|---|
| [Geoapify Free](https://www.geoapify.com/pricing/) | 3,000 credits per day shared across free projects. Five standard requests per second, with four tiles equivalent to one. |
| [Tiles and autocomplete](https://www.geoapify.com/pricing-details/) | 0.25 credit per fetched tile and one per autocomplete call. No additional geocoding for a selection. |
| Motorcycle preview or recalculation | One leg costs one, highway and toll avoidance add one each, road details add one. Four credits per request below 500 km plus one per complete 500 km. Instruction metadata has no listed surcharge. This is the documented calculation. Live responses gave no per-key credit debits to reconcile against MyProjects. |
| [HeiGIT Standard](https://account.heigit.org/info/plans) | Owner confirmed free Standard. Directions headers showed 2,000 per day and 1,997 remaining after the successful probes including initial key validation. Use 40 per minute as the published planning figure. [Reset and sliding minute windows](https://ask.openrouteservice.org/t/rate-limit-exceeded-how-does-it-work/5067) describe a reset 24 hours after the first request following reset. Account headers and dashboard govern. |

Example per tester per day with 400 uncached tiles, 30 searches, four motorcycle previews and two motorcycle recalculations is 154 Geoapify credits, plus e.g. 12 walking/driving requests against the separate Standard quota. Twenty such testers would exceed 3,000. Real tile use varies with movement, zoom, caching and retries. Stagger testers and monitor both dashboards. Do not create duplicate accounts.

Local guards are process-wide and restart with the app. Geoapify retains Part 5B's 2,500-credit UTC-day cap and existing queues. Motorcycle requests have a quiet second on each side. The provider's exact daily reset clock wasn't confirmed. UTC midnight (08:00 Manila) is the app counter boundary. HeiGIT allows locally 35 starts per rolling minute and 1,800 per rolling day. Repeated pending trips share work. A new selection aborts obsolete requests and stale results cannot replace current ones. Each HTTP attempt has a ten-second deadline. One transient retry may follow after 650 ms. The HeiGIT retry requests the primary route alone. A two-minute, per-mode preview cache requires a matching destination and start type, and an identical pin or a fresh GPS start within 10 m. Recalculation bypasses reuse. Denials and rate limits pause requests using Retry-After or reset information when available, otherwise 60 seconds or 15 minutes for quota. Local accounting cannot enforce cross-device totals. A failed request may still count. No paid fallback.

Expected recurring cost **₱0 within the free allowances**. No card, upgrade, subscription, billing setup or paid infrastructure was needed or activated here. [Geoapify Free](https://www.geoapify.com/is-google-maps-api-free/) does not automatically convert to paid. Limits can cause refusal or blocking. No paid overage mechanism was identified for the owner's free Standard access. Private billing settings were not inspected.

Keep both GEOAPIFY_API_KEY and OPENROUTESERVICE_API_KEY in the ignored root guardme.local.json. Build privately with `flutter build apk --release --no-pub --dart-define-from-file=guardme.local.json`. Neither configuration nor APK belongs in Git. Compiled keys are extractable. Avoid publishing HTTP traces, verbose build output and build intermediates. Geoapify uses an authenticated query string. Only the selected routing provider receives the necessary endpoints on generation or recalculation. Progress stays local. Existing tiles and search still transmit map area and search parameters. No emergency data enters a routing request. Optional local diagnostics retain bounded timings, counts and mode without position or credential values.

## GPS and recalculation

Preview fixes must be valid, unmocked, no older than 20 seconds and have positive accuracy. Active guidance pauses at ten seconds without a fresh fix and shows the last reliable location. Accuracy ceilings are 25 m walking and 40 m motorized. Reject endpoints snapped more than 100 m from the requested coordinates. Preview reports end offsets above 15 m. Start within 40 m walking or 65 m motorized of the mapped start. North-up is the default. Heading-up is optional. The arrow follows phone orientation at every speed. GPS course is used for road matching only.

Project each fix onto nearby segments in a local tangent plane. Advance monotonically. Initially search up to 100 m ahead. Later advances are capped by elapsed seconds times 4 m/s walking or 48 m/s motorized plus 15 m. Within that cap use the larger of 1.6 times observed displacement plus 15 m and a reliable speed allowance of 1.35 times speed times elapsed seconds plus 10 m, capped at 250 m for the speed allowance. Penalize a candidate by 0.12 times its along-route separation to prefer continuity at crossings. Freeze progress outside the match tolerance. Distance and ETA scale the provider totals by the untraveled geometry fraction. These are approximate and lack live traffic. Next-turn distances use provider vertex indexes. Destination instructions are withheld until arrival. Parallel roads, urban canyons, long GPS gaps, backtracking and missed turns can still require manual recalculation.

| Mode | Off-route corridor plus reported accuracy | Movement since first miss | Cooldown | Arrival |
|---|---|---|---|---|
| Walking | 25 m | >10 m | 60 s | 18 m |
| Motorcycle | 40 m | >20 m | 45 s | 30 m |
| Driving | 50 m | >20 m | 45 s | 30 m |

Require at least three consecutive usable misses over at least five seconds. Movement must also exceed current accuracy. Slow pedestrians get a narrower corridor and longer cooldown. Motorized modes tolerate wider roads and larger fix spacing. Two consecutive usable fixes must meet endpoint proximity, along-route remaining distance and accuracy criteria. Arrival is at the road endpoint, which can differ from the pin. A failed recalculation keeps the route, warns of outdated directions and prevents repeated automatic retries until a successful manual request after cooldown. Android network validation is a hint. Cached geometry can remain visible while disconnected, but new tiles, directions and updates may fail. No complete offline routing.

## Completed owner acceptance checklist for future reference

Do these checks outdoors only where lawful and safe. Have a passenger handle the phone during vehicle travel or inspect while legally parked. Never interact as the driver or rider in motion. Never enter a restricted road to test the app. Leave actual emergency dispatch untouched. Do not share keys, precise GPS traces or contacts in feedback.

1. On the private Vivo open GuardME, check existing settings and confirm the Map tab retains its header, credits, footer, zoom, search and recenter. Confirm the GPS dot is on the correct street. Check that controls remain reachable with the keyboard closed.
2. Search for a nearby public entrance. Check the start marker, pin, full road-following geometry, distance, ETA and mode. Check all returned cards. Tap another line and then another card. Verify the shortest time is marked Fastest. One result is valid.
3. Hold another road to preview from a pin. Confirm starting far away is refused. Restore Use GPS. Change destination and clear. Try a location with poor road access and verify no fabricated connector appears.
4. At the same endpoints switch between Walking, Driving and Motorcycle. Watch for obsolete routes after rapid changes. Check local signs, one-way restrictions and legal eligibility. Expect possible motorcycle refusals. Test a legal residential alternative if refused.
5. On foot start a short route with turns. Check position, course when available, remaining distance and approximate minutes, provider instruction and turn distance. Pan and wait for movement, verify manual exploration holds, then recenter and check follow resumes.
6. Walk a safe alternate street beyond the corridor long enough to confirm a single reroute. Remain stationary afterward and check no request loop. Approach the endpoint and verify arrival, then End Navigation. Confirm ordinary recenter still works.
7. Repeat start, turns, progress, planned lawful detour, follow, arrival and end independently as a passenger for driving and motorcycle. Record mode, approximate delays, wrong-road matches and missing turns without recording a location history.
8. While stationary in a controlled setting with another means of emergency contact, test loss and recovery of internet. Keep emergency protection available. Verify a warning and retained geometry, then restore connectivity and try Recalculate after cooldown. Do not disable emergency services to test this.
9. Check GPS denial, poor reception and permission recovery only in an appropriate test configuration. Verify guidance pauses without false arrival. Restore permission. Background and resume the app, then leave Map and verify navigation has stopped.
10. Check Home, contacts, history, production-only analytics, existing protection indicators, widget and Quick Settings availability before and after navigation. Use supervised Test Mode only for any authorized emergency simulation. Do not trigger live SMS. Record any GPS, motion or countdown conflicts.
11. Compare equal-duration stationary map and navigation runs at matched brightness and connectivity. Note battery change, heat, lag and time to first fix. Review dashboard deltas separately with other testers idle. Report pass or fail for each mode and each recovery path. Owner approval was received on 23 December 2026.

## Historical stationary checks on 22 December 2026

Flutter analysis completed with no issues. The combined single-worker Flutter run passed 163/163, including the existing 144 tests and 19 new tests. Controlled evidence includes profile requests, normalization, geometry and time, alternatives, malformed data, expressway rejection, progress, stale and inaccurate fixes, overlapping segments, cooldown, cancellation, network and quota failures, switching modes, pausing, resuming and ending the GPS subscription. This does not prove road legality or emergency behavior during movement.

The private release installed with adb install -r on the connected Vivo V2061. Warm launch reported 1,430 ms. APK size 56,065,415 bytes versus 55,409,411 bytes at acceptance of Part 5B, an increase of 656,004 bytes (641 KiB or 1.18%). Git check-ignore confirmed the root configuration and build output exclusions. A local comparison found neither key value in the Dart app source, changed Android files, new test or report.

**Stationary real-device evidence.** Used actual GPS and provider calls. The map showed an initial ±17 m fix. Search initially could not reach the server, then retry returned five suggestions. Selected a real destination and switched all three modes. Network timeouts occurred on both providers, including repeated walking failures. A walking retry did reach preview with Fit routes and Start navigation. No timeouts were hidden by fabricated geometry.

* Driving showed three alternatives with rounded times of eight minutes, the fastest at 3.2 km and the others at 3.8 km. Selected the second card and verified 3.8 km in active guidance. Recenter and End Navigation returned to the ordinary GPS sheet.
* Motorcycle recovered from a timeout and displayed 3.2 km, seven minutes and the access warning. Two stationary start, recenter and end cycles succeeded. Screen-region color sampling showed blue route pixels in both modes and additional violet pixels in the driving preview. This does not validate each road, turn or exact camera fit.
* Single PSS samples in KiB were 158,737 on Map, 156,131 and 188,139 during motorcycle guidance and 185,480 during driving guidance. The largest difference from this Map sample was about 29 MiB. Changing tile cache state and swap confound this comparison. Short Android CPU accounting windows reported 78% and 44% around map and guidance activity. Subsequent two-second top samples were 0, 0.5, 0% for motorcycle and 0, 1, 0% for driving. These samples cannot establish sustained load or isolate GPS overhead. Battery impact remains unmeasured on the USB-connected device.

* Walking displayed two alternatives at 2.3 km / 28 min and 2.7 km / 33 min after retry. Started the fastest route while stationary and saw 2.3 km / 28 min remaining. PSS measured 190,389 KiB, about 31 MiB above the Map sample. Manual recalculation timed out. The route and remaining estimate stayed on screen. Recenter and End Navigation worked and the map returned to a ±8 m GPS fix. The first candidate incorrectly announced an off-route event on manual failure. The revised banner reserves that wording for detected deviations and otherwise warns that the update failed. The lifecycle test now also checks the warning and retained distance.

These earlier measurements were stationary. The owner's subsequent manual acceptance covers the completed navigation tests. No independent on-road trace was collected.

**Initial candidate after the banner fix.** After the warning correction Flutter analysis again reported no issues and all 163 tests passed including the added assertions. The rebuilt private APK remained 56,065,415 bytes. The revised warning was confirmed in its arm64 binary. In-place installation succeeded. Warm launch reported 1,317 ms and the bottom navigation was visible. The corrected failure state was verified by widget test. A second live timeout was not deliberately induced on this build.
