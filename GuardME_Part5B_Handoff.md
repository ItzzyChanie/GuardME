# GuardME Part 5B | Engineering handoff

## Accepted baseline · 22 December 2026

The owner approved the interactive map after all manual checks passed on the physical Vivo V2061. The [implementation report](GuardME_Part5B_Report.md#vivo-acceptance-record) records the results. Flutter analysis was clean and all 144 automated tests passed on the accepted implementation. The [performance review](GuardME_Part5B_Performance.md) distinguishes trial measurements from the installed release.

The annotated Git tag [part-5b-accepted](https://github.com/ItzzyChanie/GuardME/tree/part-5b-accepted) identifies this source snapshot on main. The app version and signing configuration are unchanged. The [Part 4 handoff](GuardME_Part4_Handoff.md) remains the reference for emergency behavior.

## Restore privately

Use the tagged source with its committed pubspec.lock. Run flutter pub get. Supply GEOAPIFY_API_KEY as a string in the ignored guardme.local.json beside pubspec.yaml. Run flutter build apk --release --dart-define-from-file=guardme.local.json. Keep the local configuration, compiled APK and build logs private. The Android client embeds the key. Leave GUARDME_MAP_DIAGNOSTICS disabled for normal use.

## Accepted boundaries

- Preserve the Flutter map, foreground location, Geoapify tiles and Philippine autocomplete. The dashboard and onboarding reflect the removal of simulated data. Emergency dispatch and native triggers are unchanged.
- Network-dependent tile gaps, variable search latency and coverage, cached-only offline map areas, GPS uncertainty and shared free-plan limits are accepted for this thesis. No further tuning or provider replacement is requested.
- No routing or environmental assessment is active. Part 5C is on hold until the owner sends a separate implementation prompt and explicitly approves it.
