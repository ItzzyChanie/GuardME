# GuardME Part 5C | Engineering handoff

## Accepted baseline · 23 December 2026

The owner completed all manual physical-device checks on the Vivo V2061 and officially accepted routing and navigation, including its documented limitations. See the [acceptance matrix and provider evidence](GuardME_Part5C_Report.md) and [reliability review](GuardME_Part5C_Reliability.md). The recovery tag [part-5c-accepted](https://github.com/ItzzyChanie/GuardME/tree/part-5c-accepted) identifies this snapshot of [main](https://github.com/ItzzyChanie/GuardME/tree/main). The earlier [part-5b-accepted](https://github.com/ItzzyChanie/GuardME/tree/part-5b-accepted) remains at `ca4ce121476ea1f4311672ccb4c738b266981ca8`.

## Restore and verify privately

1. Fetch tags and inspect the accepted commit with `git rev-parse "part-5c-accepted^{commit}"`. For an independent working copy, use `git worktree add --detach ../GuardME-5C part-5c-accepted`. Use the committed lockfile and run `flutter pub get` there.
2. In that working copy create `guardme.local.json` beside `pubspec.yaml`. Supply nonempty string fields `GEOAPIFY_API_KEY` for the existing Free project and `OPENROUTESERVICE_API_KEY` for the existing Standard account. Keep values local. Verify `git check-ignore -v guardme.local.json` and an empty result from `git ls-files -- guardme.local.json`.
3. Run `flutter analyze --no-pub` and `flutter test --no-pub -j 1`. Build with `flutter build apk --release --no-pub --dart-define-from-file=guardme.local.json`. Leave optional map and navigation diagnostics off for normal builds. The installed verification build enabled local navigation timings. APKs contain extractable keys. Keep them, private screenshots, logs and build intermediates out of Git and releases.

## Accepted behavior

- The existing Flutter map uses Geoapify raster tiles and Philippine autocomplete. Selection routes from a recent GPS fix or a long-pressed start. HeiGIT Directions v2 uses `foot-walking` or `driving-car` with up to three alternatives for endpoints within 100 km. Geoapify Routing v1 uses `motorcycle` with highway and toll avoidance, instruction and road details. Suspected expressway, motorway and toll routes are withheld. No car or scooter fallback.
- `route_model.dart` and `routing.dart` normalize road geometry, IDs, provider, mode, distance, duration, maneuvers and available road metadata. The user selects among actual candidates. Fastest reflects provider time. Preview changes wait 220 ms on uncached switches. Reuse lasts under two minutes for the same mode, destination and start type with an exact pin or GPS within 10 m. Each HTTP attempt has a ten-second deadline and one transient retry after 650 ms. Each attempt consumes local budget.
- `navigation.dart` calculates progress locally using ordered segments, movement bounds, direction and structure hints. Requested fix intervals are 1.8 seconds walking and one second motorized. Maximum reported error is 25 m walking and 40 m motorized. After ten seconds without fresh GPS, guidance pauses at the last reliable location. The phone-heading arrow uses Android orientation at all speeds. GPS course informs matching. North-up and heading-up, manual exploration and recenter remain available.
- Deviation needs three usable misses spanning at least five seconds, beyond reported accuracy plus 25/50/40 m for walking/driving/motorcycle. Movement must exceed accuracy and 10/20/20 m respectively. Cooldowns are 60/45/45 seconds. A failed update retains geometry with a warning. Arrival requires two fixes near the road endpoint with accuracy, proximity and remaining geometry within 18 m walking or 30 m motorized. End, pause and disposal stop navigation tracking.

## Cost and accepted limitations

Expected recurring cost is **₱0 within existing free allowances**. [Geoapify Free](https://www.geoapify.com/pricing/) shares 3,000 credits per day and five standard requests per second. [Tiles cost 0.25 and autocomplete one credit](https://www.geoapify.com/pricing-details/). The selected motorcycle options cost four credits per short attempt, plus one per full 500 km. Local cap is 2,500 credits per UTC day. [HeiGIT Standard Directions](https://ask.openrouteservice.org/t/rate-limit-exceeded-how-does-it-work/5067) allows 2,000 per day and 40 per minute. GuardME caps starts at 1,800 per rolling day and 35 per rolling minute. Process restart clears local counters. Provider totals govern across testers. No paid fallback, new dependency, hosting, account upgrade or billing setup was introduced.

Variable connectivity, delayed fixes, magnetic interference, battery and CPU load, shared quotas, estimated travel times and incomplete road metadata remain accepted limitations. Retained geometry offers partial continuity during network loss. Fresh routing needs connectivity. The matcher cannot guarantee the correct lane or level on parallel, elevated, stacked, underground or tunnel roads. Motorcycle eligibility and local signs require independent checks.

## Regression and boundaries

Finalization passed Flutter analysis with zero issues, 176/176 Flutter tests and six standalone Kotlin check programs covering standby timing, receipt policy, 11 shake boundaries, the SOS gate, Quick Settings and widget requests. Emergency dispatch, contacts, encrypted storage, history, analytics and trigger implementations were preserved. Android activity additions handle navigation sensors, connectivity and bounded diagnostics. No live SMS was sent. Earlier [Part 4 limitations](GuardME_Part4_Handoff.md) still apply. No Part 4C.3 work was undertaken.

The route candidates remain available in memory for future facilities and environmental coverage work in Part 5D and mode-specific evaluation in Part 5E. No environmental ranking, safety scores or facility discovery were added. Part 5C is closed. Parts 5D–5G remain unstarted pending separate instructions and approval.
