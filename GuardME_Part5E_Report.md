# GuardME Part 5E | Route comparison and coverage

Accepted 24 December 2026, including the interface follow-up. The owner authorized Part 5F separately. Recovery tag `part-5e-accepted` identifies this baseline.

Work started 23 December 2026 from accepted [Part 5D](https://github.com/ItzzyChanie/GuardME/tree/part-5d-accepted), commit `e504dbcff5992330d6d11cb72381f9c49b16bc9a`.

## Environmental safety estimate

The owner subsequently requested a numerical estimate, ranking and separate evidence indicator. The initial coverage-only preview is documented below for traceability. The fastest route remains selected until the user changes it. Open **Compare routes** to see the ranked cards, or **Road data coverage** for a single route. The explanation below the cards lists point contributions for the selected route.

The estimate is an experimental preference model. It cannot predict crime, crashes, emergency response or personal safety. It has no field calibration or independent outcome validation. The weights and cutoffs below are initial engineering choices. No new lighting or sidewalk survey was conducted.

| Factor | Walking | Driving | Motorcycle |
| --- | ---: | ---: | ---: |
| Road type | 30 | 20 | 15 |
| Surface | 15 | 35 | 40 |
| Explicit sidewalk tags | 10 | — | — |
| Explicit lighting tags at night | 18 | 10 | 10 |
| Mapped assistance within 500 m | 12 | 12 | 12 |
| Public places within 150 m, day / night | 10 / 5 | 5 / 2.5 | 5 / 2.5 |

Start at 50. Multiply each available signal between −1 and +1 by its weight and its share of the route, sum, multiply by 0.625, add to 50 and round within 0–100. Missing signals contribute zero. Examples include +1 for a walking footway, +0.8 for asphalt and −0.7 for gravel. These are model preferences, not measured risk ratios. The complete mapping is in [environment_score.dart](lib/services/environment_score.dart). Provider fields follow the [openrouteservice way types](https://giscience.github.io/openrouteservice/api-reference/endpoints/directions/extra-info/waytype), [surface IDs](https://giscience.github.io/openrouteservice/api-reference/endpoints/directions/extra-info/surface) and [Geoapify routing details](https://apidocs.geoapify.com/docs/routing/).

Road inputs use geometry length. For other inputs, 32 equally spaced points use estimated passage time based on the fraction of distance traveled. Solar elevation below zero selects night weights. Lighting and sidewalk tags from unambiguous geographic candidates less than 90 days old remain approximate. They cannot establish current conditions. Local matches may be wrong.

All options use one shared area around the fastest route's midpoint. Only fresh samples covering a point contribute. The nearest facility per group contributes linearly from 1 at the pin to 0 at the radius. Additional listings cannot stack at a point. The sample may miss facilities on distant alternatives. No opening hours, staffing, entrance accessibility or emergency availability are assumed.

**Data support** is the rounded share of applicable weight backed by recognized observations. It measures input availability, not reliability. A score requires a recognized road type or surface along at least half the route and at least 25% support. Preliminary results can change as observations arrive. With at least two eligible options, the final comparison sorts by descending estimate, then ascending travel time. Unscored routes stay selectable. Different coverage and the neutral baseline can affect ordering. The app never automatically switches the route.

## Scoring build verification · 24 December 2026

The Vivo V2061 installation matched the release SHA-256 `4459bda5119ce913c792ca9f71b3a54d4870936ad0b75957c78257e25e41f673`. Static analysis found no issues. All 214 Flutter tests passed, including numeric accessibility values, narrow layout with enlarged text, spacing, ranking, missing evidence, solar context, sample expiry and mode profiles.

* Visual checks of the preview confirmed separate buttons with 22 physical pixels between modes, route chip spacing, a progress bar, day or night label, separate support indicator and an explanation of point contributions.
* A nighttime walking preview settled at 72/100 with 52% support. In a separate daytime example the fastest route lacked sufficient recognized road coverage and remained selectable without a score. The alternative showed 70/100 with 61% support. After selection the breakdown showed a base of 50, road type +12.5, surface +2.5 and assistance +4.6, rounded to 70.
* Two walking alternatives scored 66/100 with 63% and 59% support. The 13-minute option ranked first and retained Fastest and Selected. The 15-minute option ranked second. The automated suite also exercises unequal scores.
* Driving showed 65/100 with 62% support after changing the pinned start. Motorcycle updated from a preliminary 70/100 to 73/100 with 89% support. These observations concern different previews and cannot establish relative safety between modes.
* Some live directions requests timed out. Retry or changing the pinned start produced a preview. Preview testing did not start navigation, send SMS, trigger SOS, change phone connectivity or validate actual road conditions. Full offline reuse of this scoring build remains unverified on the phone.

## Interface follow-up · 24 December 2026

The owner reported that the preceding build passed their physical checks. The follow-up keeps the same estimate and ranking logic. Scores from 0 through 30 use red, 31 through 50 use gold, 51 through 80 use blue and 81 through 100 use green. The score number, progress bar and rank badge follow the same band. Gold uses darker lettering for contrast. An unavailable estimate has no band. The colors describe the modeled estimate and cannot establish actual safety.

Home rotates through 31 local tips by device date, with an update at midnight and on resume. The existing purple card and its link to Tips are retained. No network service or AI is needed. General planning references include the [emergency communication plan](https://www.ready.gov/sites/default/files/2020-03/family-emergency-communication-planning-document.pdf) and [travel checklist](https://www.gov.uk/guidance/foreign-travel-checklist).

Settings is directly below Safety Guides in More. The system back action and the app bar return to More. The main five tabs remain available outside Settings. The Design previews gallery and alternate Home switch have been removed. Contact forms, history details, guide cards, buttons and modal surfaces received spacing and layout changes. Emergency dispatch logic is unchanged.

Flutter analysis passed and all 218 tests passed. Tests covered each integer score, a rendered four-band ranking, text contrast against badge backgrounds, 31 distinct tips, midnight and resume updates, year and leap day transitions, compact navigation and Settings back behavior.

The Vivo V2061 installation matched the release SHA-256 `011e9bc2b143ffbe3e14e0cfba74ff891440aebf0184c694544b3475529ebe01`. On the phone, Settings appeared below Safety Guides, opened without tabs and returned to the five-tab layout on Back. More no longer exposed the preview gallery. Home displayed tip 17 for the device date of 24 December 2026. The four score bands and date rollover were exercised in automated tests. No device clock or emergency settings were changed.

## Initial coverage-only preview

Open a route preview and expand **Compare routes** below **Start navigation**. When the provider returns one route, the control reads **Road data coverage**. Each entry shows the provider's estimated duration and distance, the share of road geometry with surface and road type data, and the longest continuous gap for each partially documented attribute. **Select route** changes the preview. Navigation still requires an explicit start.

The owner approved retaining the existing coverage percentages and fastest default for this test. Unknown lighting and sidewalk conditions remain unscored. More complete records do not establish safer conditions. No safety formula, weights, automatic safety ranking or new lighting analysis were introduced. The Part 5D facility and OSM observations remain separate.

## Method and limits

The comparison runs on demand using loaded directions, including a restored preview. Opening it sends no additional requests. Selecting a different route uses the existing Part 5D enrichment behavior. Walking and driving read provider surface and way type ranges. Motorcycle uses surface and road class. The comparison measures presence of recorded attributes and cannot establish their accuracy or real-world freshness.

Each positive-length edge contributes its geometry length to the denominator. Only mapped provider observations with a usable value contribute to the numerator. Adjacent gaps accumulate until a recorded edge interrupts them. The usual 25,000-point limit applies. An unavailable comparison leaves directions usable. No gap is filled using another route, facility proximity or a local candidate road match.

## Offline replay

Run `flutter test --no-pub -r expanded tool/part5e_replay.dart` with the private pilot responses in ignored build storage. Missing files are skipped. The replay accepted 13 alternatives from six requests. Existing route checks excluded the Bohol response. These are related alternatives from a small pilot.

| Minimum recorded length for each attribute | Routes meeting both |
| --- | --- |
| 70% | 6 of 13 |
| 80% | 4 of 13 |
| 90% | 4 of 13 |

These thresholds are research comparisons only. One Manila alternative had road type recorded along its full length and surface data along only 3.3%, with a continuous surface gap of 1,163 m. The three Cebu alternatives had 95.6–96.5% surface coverage. No threshold controls route availability or selection.

## Verification

Flutter analysis found no issues. All 210 Flutter tests passed. Four new tests cover distance weighting, adjacent and conflicting ranges, motorcycle metadata, missing and stale observations, cancellation, manual selection and replacement of the preview. The separate pilot replay also passed.

### Vivo V2061 preview check · 23 December 2026

The installed release matched SHA-256 `7d49e7c10e02bbfc21fd974f477f4138a0336cbdda1633c8aa35b269dbb3ebe0`. The first search for the National Museum of Natural History in Manila returned a connection error. An in-app retry succeeded. The first pinned walking route showed 5% surface and 100% road type coverage. After moving the start, two walking alternatives appeared. Selecting Route 1 moved the Selected label from Route 2 while Route 2 retained Fastest. Driving and Motorcycle each returned one route. The expanded motorcycle view reported over 99% coverage for both attributes and identified gaps. No safety score appeared.

Checks used Android accessibility controls. Map line styling and visual clipping still need a visual check. Connectivity stayed on, navigation stayed off and no field inspection was performed. Offline reopening on this build remains unverified on the device.

### Indoor acceptance checklist for the Vivo V2061

Use the Part 5E build. Stay in route preview throughout. No travel, nighttime fieldwork, SOS activation or SMS is needed.

1. With internet access, open **Map** and select a destination. Hold a point on a nearby road to set a pinned start. Try a different starting point if the provider cannot find a route.
2. Choose **Walking** and scroll the bottom panel up. Below **Start navigation**, expand **Compare routes** for multiple options or **Road data coverage** for one. Verify all rows can be read without clipped text.
3. Check the displayed time and distance against the route chips. Partial coverage should show a longest gap. Verify the estimate bar, time of day, separate data support indicator and point breakdown. With insufficient evidence, check that the app withholds the number. When at least two estimates are ready, compare their order with the Fastest label.
4. When alternatives exist, check that the fastest is selected initially. Tap **Select route** on another row and check that the selected label, highlighted map line and route chip change together. Navigation must stay off.
5. Switch to **Driving**, then **Motorcycle**. Reopen the comparison after each successful request. Check that old results disappear. A single result or a provider rejecting a route is possible. Mark unobserved cases as untested.
6. Optionally test offline reuse after loading a route. Disconnect mobile data and Wi-Fi, wait for the offline indicator, then close and reopen the comparison. Leave Map and return without terminating GuardME. Tap **Show last route** and check the comparison again. Restore connectivity afterward.

For each check, record pass, fail or untested. For a failure include the travel mode, the button pressed, the expected result and what appeared. Omit personal locations from screenshots.
