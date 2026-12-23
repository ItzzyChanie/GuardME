# GuardME Part 5D | Nationwide package distribution assessment

23 December 2026 · Local experiment and deployment decision · No publication

## Decision

**Proceed to a limited, offline distribution pilot. Keep nationwide remote delivery on hold.** One regional extract can be processed economically on this laptop. For the thesis, retain the existing seven sections and trial owner-selected, versioned regional data files delivered directly to testers. On the phone, load only the sections intersecting the selected route. A remote service is optional. The first import pilot should work with a local file before any host is selected.

The current release still uses bundled data. It has no remote downloader or external package importer. Its ordinary route and Places queries remain available wherever the providers support them. No app or device changes, publishing, billing setup, new accounts, map API requests or emergency actions occurred in this assessment. Additional recurring service cost **₱0**. Mobile data charges and future host availability cannot be guaranteed.

## What changed the decision

1. [OpenStreetMap France](https://download.openstreetmap.fr/extracts/asia/philippines/) lists 18 regional PBF files. The listing reviewed ranged from 15M to 106M. Only **Central Visayas** was downloaded. The [Geofabrik Philippines listing](https://download.geofabrik.de/asia/philippines/index.html) showed about 589 MB for a national PBF, which was not downloaded. The two sources use different boundaries, update times and packaging. Do not sum regional files as a deduplicated national database.
2. A first pass found 8,213 populated cells. Twelve exceeded GuardME's 499-record limit. Omitting them removed the entire first Cebu route from eligibility. Subdividing just those twelve into four children each produced 8,249 readable-size sections. The current application accepts only 256 index entries, four regions per route and 512 edges per region. A single regional index already exceeds that first limit by a factor of 32.
3. Dense cities and rural areas have very different transfer needs. Bundling a large area reduced file count but could increase bytes for one Cebu preview by nearly 19 times. Select the distribution unit separately from the matching unit.
4. Neither candidate coverage nor a successful download measures physical safety. With **104,693 highway ways**, the Central Visayas PBF contained just 1,915 ways with a lighting key (1.83%), 1,750 with the general sidewalk key (1.67%), 42,149 with a surface key (40.26%), 14,429 with access (13.78%) and 149 with motorcycle (0.14%). These are counts of keys across different way types, including negative values. They are **not route-length coverage** or an evaluation of eligible roads. The general sidewalk count excludes side-specific keys. There were 2,887 crossing nodes and 95 street-lamp nodes.

## Measurements on the development laptop

The source was [central_visayas-latest.osm.pbf](https://download.openstreetmap.fr/extracts/asia/philippines/central_visayas-latest.osm.pbf) with replication timestamp 2026-12-23 00:20:21 UTC. The file was 28,993,291 bytes, downloaded in 79.8 seconds on one connection. The study used Python 3.11 and an isolated copy of pyosmium 4.2.0 under ignored build storage. No dependency was added to Flutter or Android.

|Measurement|Observed result|
|---|---:|
|Complete regional scan, four packing strategies and route simulations|21.57 s elapsed, 21.83 s CPU|
|Peak Windows process working set|147,779,584 bytes, about 141 MiB|
|Filtered gzip section bodies|19,405,601 bytes|
|Median / 95th percentile / largest section|1,872 / 5,455 / 17,091 bytes|
|Single regional JSON index|1,321,235 bytes|
|Small lookup tables for the finest download strategy|164 tables, median 5,741 B, maximum 10,630 B|

The experiment streamed the PBF using a sparse node location index, then retained one region's filtered feature records in memory. It did not process the entire country. It generated regional test archives in memory and retained aggregate results. Reported time excludes initial download, software installation, publishing, mobile unpacking and physical validation. A larger or denser region may use much more RAM. Test one at a time and spill to disk if needed. No national runtime or memory guarantee follows from this measurement.

The grid uses 0.0095° cells (roughly 1 km here) with 0.0002° padding, preserving way IDs and geometry. Segment bounding rectangles can include features outside the desired footprint. Cross-border processing will need adjacent-source checks and deduplication by OSM type and ID. Unresolved density, missing geometry or stale input must remain explicitly unavailable.

### Download granularity

The simulator put gzip sections, a local index and an ODbL notice into each ZIP. Each bundle uses a deterministic grid address and content digest. Sizes below are actual encoded file bytes. The first Cebu and Bohol columns use the current four-section selection rule and exclude lookup data and network overhead.

|Base cells per bundle|Bundles in region|Total ZIP bytes|Largest ZIP|Cebu route 1|Bohol geometry|
|---|---:|---:|---:|---:|---:|
|1 × 1|8,213|25,069,276|28,934|57,415|3,430|
|2 × 2|2,418|22,872,971|92,734|173,092|5,422|
|4 × 4|721|22,229,808|321,646|321,646|21,867|
|10 × 10|164|22,018,705|1,076,797|1,076,797|108,694|

For a future online pilot, use fine cells and small lookup tables. For offline sideloading, aggregate them into one region file with a lookup table and bounded individual reads. A full regional import and random-access performance have not yet been tested. The rejected Bohol entrance remains rejected. Its stored provider geometry is used only for research.

### Route seams and cache reuse

The alternative experiment allowed up to eight sections and split long geometry edges into analysis-only pieces no longer than 15 m. The original provider geometry, navigation, route acceptance and matching were untouched. Eligibility means the tested edge endpoints fit inside the same padded section. It says nothing about whether a matching road or usable tag was present. These results apply only to the four stored examples.

|Stored geometry|Current four-section eligibility|Eight, original edges|Eight, short pieces|Cold body bytes including lookup|Cold file requests|Additional bytes in sequence|
|---|---:|---:|---:|---:|---:|---:|
|Cebu first|93.7%|93.7%|100%|67,542|3|67,542|
|Cebu alternative 2|53.8%|84.6%|100%|109,930|5|42,388|
|Cebu alternative 3|54.6%|84.9%|100%|109,930|5|0|
|Bohol geometry only|100%|100%|100%|11,621|4|11,621|

With the fine grid, the three Cebu alternatives together needed 109,930 distinct bytes, compared with 287,402 bytes if each request started empty. The model assumes the files remain cached at one version. Short pieces may increase false matches if used directly for alignment. Use them for file selection only, preserve the original orientation and continuity checks, and verify field accuracy before changing the matcher. Longer trips can still exceed eight sections. Unvisited lengths remain outside coverage.

A second experiment used all seven previously bundled assets and 14 stored provider geometries in six locations. Grouping the two Cebu neighbors reduced the data from seven ZIPs totaling 62,804 B to six totaling 62,425 B, plus a 1,735 B catalog. The Cebu pair required one 19,251 B download instead of two totaling 19,630 B. This smaller study uses the original hand-selected boxes. It does not estimate citywide demand.

## Nationwide capacity and cost

The regional directory's rounded sizes summed to 691M, including Central Visayas at 28M. A **sensitivity calculation** multiplying its measured ZIP totals by 691/28 gives roughly 543–619 MB per national snapshot, excluding locators, staging, signatures, previous releases and retained source files. This assumes equal package-to-source ratios everywhere. It is neither a measured national size nor a storage commitment. Two full snapshots under that scenario exceed 1 GB. Urban density, border duplication and tags may substantially change it. Only a representative second region and additional sampling can narrow this uncertainty.

For a monthly model, assume 30 days, six previews per tester per day and 109,930 bytes per uncached preview (the larger observed Cebu example). These are **payload scenarios**, excluding HTTP/TLS overhead, retries, catalog refreshes, release downloads, and all existing map and routing traffic.

|Testers|All previews cold|70% of payload served from phone cache|
|---|---:|---:|
|20|395.75 MB|118.72 MB|
|100|1.98 GB|593.62 MB|

At 100 testers and five files per cold preview, this means up to 90,000 file requests per month for the example. Large bundles change the result. At 1,076,797 B per preview, 100 testers would transfer about 19.38 GB before overhead. A 5 GB allowance is therefore not safe for every layout. A repeated local read consumes no remote egress. Server CDN hits and phone cache hits must be counted separately.

### Distribution options checked

|Option|Verified condition and decision|
|---|---|
|Bundled sections or direct file transfer|No host or billing. Existing assets work now. App updates are required to change bundled files. A separately versioned import is the preferred next experiment.|
|[GitHub Releases](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases)|Up to 1,000 assets per release, each under 2 GiB. GitHub publishes no fixed overall release bandwidth cap, but its [acceptable use policy](https://docs.github.com/en/site-policy/acceptable-use-policies/github-acceptable-use-policies) permits throttling or suspension for excessive use. Consider infrequent downloads of versioned regional data distributions tied to the project, after permission. Avoid making a mobile client depend on thousands of per-cell assets. Never ship a private repository token or release the keyed APK.|
|[GitHub Pages](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits)|1 GB published site and 100 GB/month soft transfer limit. An unsuitable long-term bulk archive given rollback storage, site purpose and throttling risks.|
|[Cloudflare Pages](https://developers.cloudflare.com/pages/platform/limits/)|Free sites allow 20,000 files and 25 MiB per asset. Central Visayas alone would use over 8,000 small files before indexing. No assumption of unrestricted dataset hosting.|
|[Cloudflare R2](https://developers.cloudflare.com/r2/pricing/)|Standard free allowance includes 10 GB-month, 1 million Class A and 10 million Class B operations. [Getting started](https://developers.cloudflare.com/r2/get-started/) requires subscription checkout. Excluded because this project must avoid billing exposure.|
|[Supabase Storage Free](https://supabase.com/pricing)|1 GB storage, 5 GB egress and a separate 5 GB cached egress allowance. [Low-activity projects may pause](https://supabase.com/docs/guides/deployment/going-into-prod). Technically plausible for a limited region if explicitly authorized, with no automatic upgrade. Insufficient demonstrated headroom for national rollback, and no new account is authorized.|
|[Public Overpass](https://dev.overpass-api.de/overpass-doc/en/preface/commons.html)|Useful for isolated research. The operator discourages relying on shared servers as an app backend. Do not scrape a national grid or poll from every device.|

No external hosting arrangement was activated. Provider capacity is not approval to upload or redistribute. The existing API budgets remain independent. No provider plan was changed.

## Proposed next experiment and safeguards

1. **Prepare a local, dated Central Visayas package.** Use one public source revision, record its bounds and omissions, and retain full attribution. Do not combine stale and new ways silently. The current bundled loader needs a separate regional directory and per-group indexes. It cannot ingest this study's national-scale catalog.
2. **Verify an import on the Vivo.** A user-selected data file should be validated before switching versions. Use bounded file counts, decoded sizes, path validation and a trusted manifest. Keep the last valid version until replacement succeeds. Check corrupt files, rollback, offline launch, the 90-day freshness rule, low storage, long routes and region boundaries. An 8 MiB experimental cache is only for selected online bundles. An offline region requires its own storage budget and temporary space for replacement.
3. **Keep dispatch and navigation independent.** Read intersecting files only after route availability, deduplicate alternatives and cancel obsolete work. Skip expired, ambiguous and unvisited lengths. No background downloads on GPS updates. A future remote request can reveal an approximate area from its grid ID and IP address. Use HTTPS, omit exact coordinates and private app information, and avoid storing trip histories. A content digest detects corruption only if the expected digest is trusted. Authenticate release metadata independently before public use.
4. **Validate before expanding.** Compare a dense Luzon region and a Mindanao region separately if authorized. Measure resource use, actual tag availability, successful updates, cold and cached bytes, physical association correctness, and mobile battery cost. A no-billing distribution decision still requires measured storage and bandwidth headroom, verified terms, and owner approval to publish.

### Licensing and reproducibility

© OpenStreetMap contributors. Data from [OSM France](https://www.openstreetmap.fr/open-data/) and the earlier GuardME pilot. Adapted databases are offered under [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Keep [OSM attribution and license links](https://www.openstreetmap.org/copyright), source snapshot and modification notes with every data release. Offer the applicable derived database or permitted reconstruction material under ODbL when distributing publicly. No personal routes, tester details or keys belong in archives. Public source extracts are build inputs, not a public delivery service for clients.

From the project root, run `python -B tool/part5d_distribution.py` for the seven-section comparison and `python -B -m unittest discover -s tool -p test_part5d_distribution.py` for the seven simulation tests. The first script writes local examples under ignored `build/distribution-study/`. Only public OSM assets, catalog fields and notices enter the generated archives. Routes are evaluated separately if the private fixtures are present.

For the single-region experiment on this machine, run `$env:PYTHONPATH='build/osm-study-libs'` in PowerShell followed by `python -B tool/part5d_region_scale.py`. The input is `build/central_visayas.osm.pbf`. The script performs no downloads. Replacing the input with a newer snapshot can change all counts. No source PBF, package upload, build secret or third-party Python library was added to Git.

**Verification** All seven new offline tests passed, covering selection and cap handling, grouping and determinism, repeated reads, corruption and interruption, expiry, eviction, archive contents and transfer arithmetic. The actual phone has not executed this proposed delivery mechanism. No Flutter or native code changed, so the prior 203-test release and its installed APK remain unchanged. Part 5D is open and Part 5E remains unstarted.
