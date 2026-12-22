# GuardME Part 4E | Recent Alerts and Emergency History

## v0.5.0 finalization · Android 0.5.0 (3)

Accepted with documented limitations. The owner accepted the earlier Vivo trials, so no additional physical acceptance tests were performed during finalization. Flutter analysis was clean, all 122 Flutter tests passed and all six native check groups passed. See the [engineering handoff](GuardME_Part4_Handoff.md) for build verification and remaining limits. Persistent Notification SOS (Part 4C.3) remains deferred.

## Original acceptance evidence

22 December 2026 · Physical verification completed with the limitations below

The original Stitch Home and Settings screens were reviewed via Stitch MCP. No dedicated history design was identified. The approved View All route reuses the Home panels and warning and information icons. Recent Alerts replaces the two samples with the two newest retained events. History supports activation method and local calendar date filters. Details show the method, time, mode, countdown, location source or availability, and separate recipient send and delivery outcomes. Recipient numbers are positions within one event. Individual and bulk deletion require confirmation and affect only the history database.

Safety Features uses the existing tile icon helpers and text styles. The lock preference and launcher action retain their original handlers. Each See how it works link opens a scrollable informational dialog. See [the analytics report](GuardME_Part4D_Report.md) for privacy, lifecycle, retention and recovery.

## Automated verification

Flutter analysis passed. All 122 Flutter tests passed including four new history and help tests. Tests cover restored channel snapshots, late and duplicate updates, cancellation, interruption, partial delivery, exclusion of simulations, deletion notifications, dashboard icons, empty and populated cards, navigation, confirmation cancellation and help. Native Kotlin checks passed for 11 shake boundaries, standby timing, tile authentication, the shared gate, widget requests and duplicate or final receipt handling. The Flutter snapshot test uses a mocked channel. Device checks are required for encrypted persistence.

## Physical evidence

Vivo V2061, Android 12. The starting build reported 0.4.0 with Automatic Emergency SMS off, two selected contacts, Motion Detection off and the lock-screen switch off. Status bar and Home avatar areas are masked in the report images. The floating Vivo control and scroll position can vary between captures.

| Screen | Baseline | Candidate |
| --- | --- | --- |
| home | ![Before](docs/part4de/before-home.png) | ![After](docs/part4de/after-home.png) |
| alerts | ![Before](docs/part4de/before-alerts.png) | ![After](docs/part4de/after-alerts.png) |
| settings | ![Before](docs/part4de/before-settings.png) | ![After](docs/part4de/after-settings.png) |
| features | ![Before](docs/part4de/before-features.png) | ![After](docs/part4de/after-features.png) |

| Help dialog | Opening | Scrolled |
| --- | --- | --- |
| Lock-Screen SOS | ![Lock help](docs/part4de/lock-help.png) | ![Lock information](docs/part4de/lock-end.png) |
| Home-Screen SOS Widget | ![Widget help](docs/part4de/widget-help.png) | ![Widget information](docs/part4de/widget-end.png) |

Both help links opened their own scrollable dialog. Got it returned to Settings with the lock preference still off and Add SOS Widget present. No permission prompt, pin request or countdown opened from help. The launcher and preference callbacks remain in place. No change to either preference was needed for the help checks.

The release build succeeded and installed over the existing app using adb install -r. SHA-256 was `502522D71D3DD28119F444D042D7516966D730F04A990E4DBAA2739F8DDC5754`. This locally signed build uses the project's existing debug signing configuration.

## Acceptance log

Images named in backticks are local evidence under `docs/part4de/`. They include individual event times and are excluded from Git. The linked comparisons and help screens were reviewed for redaction. APK hashes and device observations refer to the earlier acceptance candidates.

| Check | Evidence |
| --- | --- |
| DE1 | Passed. Limited, two dashes and zero Alerts Sent. No sample alerts. [Empty View All](docs/part4de/empty-history.png). |
| DE2 | Passed. Owner cancelled the real countdown. Home (`manual-alerts.png`) updated without refresh. Details (`manual-details.png`) showed production, Cancelled, zero sent and no submission. Android last SMS use was over 11 hours earlier. |
| DE3 | With Motion Detection on and messaging disabled, the owner shook the phone and no countdown appeared. The existing arming policy requires SMS authorization. No shake event was fabricated. Once authorized, the owner performed the DE6 shake. Android recorded one foreground gesture lasting 483 ms and a 12 ms final-sample delay. |
| DE4 | Passed. Owner cancelled the tile countdown. Filtered record (`filtered.png`) and detail (`tile-detail.png`) show the correct source and no submission. |
| DE5 | Passed. Owner cancelled the actual widget countdown. Recent Alerts (`shortcut-alerts.png`) showed widget then tile, both cancelled. Alerts Sent stayed zero. |
| DE6 | Owner explicitly approved one production shake to the two consenting selected contacts. One 3,000 ms countdown, two native handoffs at elapsed 204902 and 204986 ms, then delivered at 218596 ms. The native gesture count was one and submissions remained two after disarming. No retry. Owner confirmed one message in each inbox. History (`production-history.png`) showed one Shake SOS. Details (`production-details.png`) showed two sent and two confirmed delivered, location unavailable. Home (`production-alerts.png`) counted one alert. Native transitions were observed during the send. The Home comparison was made after closing the result sheet. |
| DE7 | Verified newest first (`chronology.png`), matching timestamps, trigger attribution, details, and the method filter. [Choosing the previous date](docs/part4de/date-filter.png) excluded both current-day events. |
| DE8 | Update retained the two selected contacts and disabled messaging. Background process termination changed PID 5475 to 17209. Reopened Home (`reopen-alerts.png`) retained both latest events. With mobile data off and Wi-Fi disabled Android reported no default network. Cold start after force-stop (`offline.png`) retained both cards. Restored Wi-Fi and checked all three (`recovered.png`). Boot count advanced from 154 to 155. After first unlock the owner and device screenshot (`postboot.png`) confirmed all three cancellations. Same-signed APK replacement (`update-alerts.png`) later preserved both the delivered and interrupted records. This was a same-version reinstall. |
| DE9 | Two rapid ADB taps on the physical production Home button with SMS disabled, followed by a force-stop during countdown, produced one Interrupted record (`interrupted-alerts.png`) and zero sends after restart. No additional live dispatch attempted to test cooldown. |
| DE10 | Owner authorized only the three cancellations. Individual confirmation (`delete-one.png`) left two records (`two-left.png`). Clear confirmation (`clear-confirm.png`) left [empty history](docs/part4de/cleared.png) and [zero sends](docs/part4de/cleared-alerts.png). [Both contacts remained selected](docs/part4de/restored-home.png). The later interrupted record is retained. |
| DE11 | Compared Home, alert area, settings and navigation on the Vivo. Existing icons, panels, text hierarchy, colors and navigation remain visible. One empty card takes less space than two samples. The two new help links and icons increase Safety Features height. A Flutter test at 390 logical pixels wide loaded 10,000 events and displayed the count and two newest cards without an overflow. Large counts were deliberately kept off the device. |

## Last physical acceptance state and limits

The [lock-screen consent dialog](docs/part4de/lock-confirm.png) opened and Cancel kept the preference off. Add SOS Widget brought the installed launcher's ConfirmPinActivity into focus. Back returned to GuardME without adding a second widget. The original widget worked in DE5. No new lock-screen opt-in, duplicate placement or locked transmission was performed. Restricted hosts remain write-only for history. Lock-screen privacy was checked in code and was not independently re-tested while locked in this run.

Automatic Emergency SMS, Motion Detection, Background Protection and lock-screen activation are off. Test Mode remained owner-controlled. The phone retains two selected contacts, Wi-Fi on and mobile data off. History contains one interrupted manual event and one delivered shake event. The earlier three cancellations alone were removed with owner approval.

The check did not replay a carrier callback after process death, force a production cooldown violation, or send additional messages to simulate partial delivery. Those edge cases have automated or source-level evidence only. No claim of reliable locked standby shake detection is made. The prior Part 4B limitation remains open.
