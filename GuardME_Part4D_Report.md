# GuardME Part 4D | Safety Analytics

## v0.5.0 finalization · Android 0.5.0 (3)

Accepted with documented limitations. The owner accepted the earlier Vivo trials, so no additional physical acceptance tests were performed during finalization. Flutter analysis was clean, all 122 Flutter tests passed and all six native check groups passed. See the [engineering handoff](GuardME_Part4_Handoff.md) for build verification and remaining limits. Persistent Notification SOS (Part 4C.3) remains deferred.

## Original acceptance evidence

22 December 2026 · Android · v0.5.0 · Build 3

## Dashboard decisions

Both Home variants in Stitch project 8988888962185297581 and the Vivo baseline showed the same three metrics. Flutter already had an extra Preview badge, outlined Material icons, a tap countdown and Sample labels. The countdown and navigation remain unchanged. The owner approved Limited and explanatory tooltips on the two unavailable values.

| Existing card | Source |
| --- | --- |
| Danger Reported (8) | — until a real report submission workflow exists. The map currently opens a preview. |
| Safe Arrivals (24) | — until there is an explicit arrival confirmation. Cancelling a countdown says nothing about arrival. |
| Alerts Sent (3) | Number of retained production events with at least one successful Android sent callback. Each event counts once regardless of recipient count. Empty history gives zero. |

## Event lifecycle

The coordinator generates a random ID after presentation guards allow a countdown. Manual, shake, Quick Settings and widget activations use the same channel. The coordinator emits changes, skipping identical snapshots. Only countdown creation inserts a row. Deletion and late callbacks share one serialized worker. A deleted event cannot be recreated by submission or delivery reports.

Android SQLite stores one AES-GCM encrypted JSON payload per random ID in the app's no-backup directory. Android Keystore holds a separate key. Each write uses a new IV and authenticates the ID. No additional packages, timers, services or wake locks. Storage errors must not block SOS. An abrupt stop can lose writes still in the queue. Clearing app data, uninstalling or losing the key can make history unavailable. No historical sends are imported.

The existing explicit SMS receiver uses the random event ID and recipient ordinal in its callback URI. It can update an existing record after the in-memory attempt expires. Sent and delivery are independent. Successful submission requires Android RESULT_OK. Confirmed delivery additionally requires a decoded successful 3GPP status report. Missing, unsupported and temporary reports never establish receipt. Process recovery marks unfinished activity inactive. Late evidence can still resolve unknown outcomes. Force-stop and reboot may prevent callbacks from reaching the app.

MainActivity receives a snapshot at load and incremental notifications thereafter. A sorted index and running sent total feed the two dashboard sections. Startup decrypts all rows and memory grows with history. Retention is local until explicit deletion. No phone numbers, names, message bodies, GPS coordinates or sensor readings are stored in history. The restricted shortcut hosts can record but cannot request the history list or deletion.

See [Part 4E](GuardME_Part4E_Report.md) for shared verification, screenshots and remaining acceptance work.
