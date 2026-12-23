# GuardME 5D | Regional OpenStreetMap pilot

23 December 2026 · Supplemental feasibility results · Awaiting owner review

## Finding

Small OSM packages work for local observation lookup. Seven packages covering **parts of six Philippine areas** and their manifest total **59,945 bytes**. The application loads relevant packaged geometry after a route is selected. It makes no network requests for these assets and sends no personal coordinates to their source. The original routing, map, GPS, Places and emergency flows retain their existing requirements.

This resolves the earlier lack of raw samples for six corridors. It does not establish nationwide tag completeness or physical road accuracy. Outside package coverage, GuardME still attempts its normal provider-based environmental analysis across the Philippines. No paid service, new dependency, external host, nationwide download, automatic package updater, score or ranking was introduced.

## Pilot method

### Release and physical device

Static analysis passed with no issues. **203/203 Flutter tests passed**, including seven new regional tests. The release grew from 56,377,643 to 56,618,275 bytes (+240,632 bytes, approximately 0.43%). All seven compressed sections and their index matched the original asset files byte for byte inside the release. ADB installed it in place on the Vivo V2061. The installed and built APKs shared SHA-256 `7bf66392805c38b868a8c307e8d9cb656feb7bc630f3317b3145392416485f0f`.

On the Vivo a pinned walking preview near the National Museum of Natural History, Manila displayed **possible matches on 84% of route** while the online area request was still pending. Start navigation was available. This is a different route from the replay below. No guidance, SOS or emergency SMS was started. The check verifies local processing on a connected device. It does not validate road correctness, internet-free route generation, physical lighting, battery impact or the compass against an independent reference.

To repeat the preview, search for the museum on Teodoro M. Kalaw Sr. Avenue in Manila. Hold the map a short distance east of the pin to choose a walking start. Check the preview for local OSM coverage. Change destination outside the sampled areas and confirm ordinary route controls remain available. Exact percentages depend on the returned route. Record mismatched levels, missing sidewalks and lighting separately during an authorized local survey.

### Acquisition

The earlier corridor-shaped Overpass queries failed. For this separate study, small rectangular [Overpass](https://dev.overpass-api.de/overpass-doc/en/preface/commons.html) extracts obtained highway ways, crossing nodes and street lamps from public test areas. The request limited server execution to 15 seconds, memory to 32 MiB and output to 500 elements. The first Cebu response reached the cap and was discarded. Two smaller sections with a narrow overlap succeeded. Eight requests total including the rejected 270,929-byte response. Each of the seven accepted extracts reported the same database snapshot, **2026-12-23 07:39:36 UTC**. This is the database date, not a field inspection.

|Public sample|Elements|Source bytes|Package bytes|Request ms|
|---|---:|---:|---:|---:|
|Manila|169|104,130|5,868|1,711|
|Cebu west|280|154,148|8,979|1,523|
|Cebu east|297|161,985|9,441|1,381|
|Davao|102|55,827|3,527|1,302|
|Baguio|442|303,232|16,462|2,055|
|Los Baños|316|193,202|13,383|1,655|
|Janlud, Bohol|3|6,461|951|698|

There are 1,609 package records, representing 1,566 distinct objects after deduplicating by OSM type and ID. They include 1,353 highway ways, 184 crossing nodes and 29 lamp nodes. Of the ways, 225 contain a lighting key, 75 the general sidewalk key, 662 a surface key, 139 access and 23 motorcycle. Objects in the region may be far from the route.

[HeiGIT ohsome v2](https://docs.ohsome.org/ohsome-api/v2/how-to-guides/examples/notebook_extraction.html) was also investigated. Two connection attempts to request a Manila sample failed before a usable response, so its key eligibility and available quota were not confirmed. No data from it is included.

## Offline replay on actual provider geometries

The replay uses the same first route geometries and endpoints as the [initial pilot](GuardME_Part5D_Report.md). Each percentage uses full geometry length as denominator, including unmatched edges. Candidate means one provisionally aligned OSM way. Ambiguous means overlapping candidates or unresolved structural evidence. A tag percentage records a value on a candidate way, including explicit negatives. The sidewalk column includes side-specific keys. This is evidence availability, never a claim of continuous infrastructure.

|Route|Candidate|Ambiguous|Outside|Lighting tag|Sidewalk tag|Surface tag|Access tag|Foot tag|Crossings / lamps within 18 m|Local ms|
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
|Manila walk|84.6%|2.9%|0%|40.9%|1.6%|34.4%|0%|2.7%|4 / 0|495.5|
|Cebu drive|67.2%|10.0%|0%|51.6%|48.0%|65.5%|2.0%|0%|35 / 0|29.1|
|Davao motorcycle|98.4%|1.6%|0%|14.9%|87.9%|87.9%|9.3%|9.3%|5 / 0|13.1|
|Baguio walk|53.9%|20.9%|0%|5.9%|2.4%|39.0%|0%|0%|25 / 0|18.8|
|Los Baños drive|49.7%|10.8%|0%|34.3%|18.8%|30.2%|0%|11.4%|14 / 5|12.5|
|Bohol motorcycle geometry only|99.0%|1.0%|0%|0%|0%|11.3%|0%|0%|0 / 0|5.9|
|Manila clinic walk, partial area|13.9%|0.9%|85.2%|0%|0%|0%|0%|3.5%|0 / 0|3.6|

* The Bohol destination failed the original 100 m entrance test. Inspecting the returned road geometry in the research harness did not override app navigation rules. The clinic walk illustrates a route leaving the package footprint.
* All matched lighting values in this sample were yes. No matched road supplied lit=no. Unobserved lengths cannot be called dark. Street lamp and crossing nodes are deduplicated by ID and reported only as nearby features. Their existence does not verify operation, usability or the correct road level.
* No candidate length carried an explicit motorcycle or motor_vehicle tag, including Davao, despite motorcycle tags elsewhere in the extracts. Preserve the existing exclusions and check signs. Zero means no measured tag coverage in the evaluated sample.
* Times include loading, decoding and matching on Windows in the Flutter test runtime. Manila included cold initialization. These are individual measurements, not mobile timings. The app publishes provider data first and can display local coverage while Places requests are still pending. Navigation never waits for the result.

## Implementation and limits

* `tool/osm_regions.py` filters out unrelated tags and metadata, retains IDs, quantizes coordinate pairs to 1e-7 degrees, and writes versioned gzip JSON and a bounding-box index under `assets/osm/`. Files are registered in `pubspec.yaml`. The seven files ship with the APK. Only selected assets are decoded on demand. Adding areas requires a package build and app update in this pilot.
* `lib/services/osm_regions.dart` selects packages containing both edge endpoints with a 0.0001° inset. It assigns each edge to at most one package. The source can miss a long way crossing a box without a node inside. A seam-crossing edge can remain unevaluated. Missing, expired, failed, ambiguous and outside observations stay distinct. Physical verification dates remain unset.
* A maximum of four compressed files are cached in map-session memory, each capped at 128 KiB compressed and 512 KiB decoded. The index supports up to 256 sections. Per selected route the reader considers four packages, 512 edges per package and 500,000 candidate comparisons per package. Edges beyond these limits stay outside evaluated coverage. The reader rejects future or 90-day-old snapshots, malformed records, oversized data, duplicate IDs, unknown formats and index mismatches. Gzip integrity and local APK signing protect packaged assets. No remote download trust mechanism is assumed.
* `road_evidence.dart` retains the conservative two-endpoint alignment checks described in the main report. Geometry decoding and matching use a background isolate on Android. Ambiguous matches yield no road tags. `environment.dart` stores candidates separately from route provider observations. `map_preview.dart` shows possible local road-match coverage, not a confidence score. A percentage of candidate length cannot measure whether the correct road was identified.
* `test/osm_regions_test.dart` exercises shipped assets, cache reuse, missing data, nearby nodes, clipping, corruption recovery, expired/future packages, stale results and failure isolation. `tool/part5d_replay.dart` measures real pilot geometry when private research inputs are present.

## Reproduction, licensing and next checkpoint

The packaged geographical database and its index are **© OpenStreetMap contributors**, offered under the [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/). See [OpenStreetMap copyright](https://www.openstreetmap.org/copyright) and [OSMF attribution guidelines](https://osmfoundation.org/wiki/Licence/Attribution_Guidelines). Keep notices with the data and make the corresponding derived database available under ODbL if publicly distributed. Do not distribute the private APK or credentials. Map attribution remains linked in GuardME.

For local study, run `python -B tool/osm_regions.py` to rebuild from ignored public-area source files. It preserves existing bundled packages for missing inputs. For a single missing public study area, `python -B tool/osm_regions.py --fetch Manila` is an explicit research request. Check service policy first. Do not automate bulk retrieval or use shared Overpass as a mobile backend. Run `flutter test --no-pub -r expanded tool/part5d_replay.dart` for aggregate results when the route fixtures are available.

For broader deployment, seek licensed regional extracts with repeatable updates and precompute sections offline. Confirm hosting rights, transfer caps, integrity, update and eviction behavior before offering remote packages. The current pilot does not require a server. Prioritize independent field checks of ambiguous pairs and side-specific sidewalk and lighting evidence, then compare true match accuracy and missing lengths by mode. No numerical assessment is justified from these samples alone.
