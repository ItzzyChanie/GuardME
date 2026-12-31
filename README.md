# GuardME

## Part 6D accepted on 31 December 2026

Hard Fall Detection is optional and off by default. Use Test Mode for rehearsal. Live monitoring requires GuardME open and unlocked, both motion sensors, selected contacts, Automatic Emergency SMS consent and explicit confirmation in Settings. A potential fall opens the shared countdown. Cancel SOS stops the alert before submission. Changing mode disarms monitoring.

A controlled test reached one consenting recipient after a TNT reload. Android reported delivery and the recipient separately confirmed one message with coordinates and a timestamp. A previous attempt failed with modem error 16. The cause was not established.

This experimental detector can miss falls or activate accidentally. A phone drop can resemble a fall. Human-fall recognition accuracy and background reliability remain unverified. Personalized foreground Tulong remains the qualified voice scope.

[Acceptance report](GuardME_Part6D_Official_Finalization_and_GitHub_Backup_Report.md) · [Roadmap](GuardME_Part6C_Roadmap.md) · [Preservation](docs/part-6d-preservation.md) · [Part 6E handoff](docs/part-6e-handoff.md)

Recovery tag `part-6d-foreground-integration-accepted` preserves the accepted foreground implementation. The internal APK is unsuitable for public app distribution.

## Part 6C accepted on 30 December 2026

Voice Detection can start an emergency countdown while GuardME is open, unlocked and actively listening. It is optional and starts off. Keep Test Mode on for rehearsals. Changing mode stops the session. For live use, check the selected contacts, Automatic Emergency SMS consent and default SIM before switching on Voice Detection. A match can send real SMS when the countdown ends. Cancel on the original SOS sheet to stop the alert. After a live sheet closes, listening requires a fresh opt-in.

On a Vivo V2061 the live trial took three spoken attempts. One selected contact confirmed one message through the owner. Android delivery remained unknown. Wind, fan airflow, other speakers and television can interfere. A genuine command can be missed and other sounds may trigger an alert. Manual SOS, shake, the widget and the Quick Settings tile remain available.

See the [technical report](GuardME_Part6C_8_Live_Voice_SMS_and_Finalization_Report.md), [roadmap](GuardME_Part6C_Roadmap.md) and [Part 6D assessment handoff](docs/part-6d-handoff.md). The recovery tag is `part-6c-foreground-accepted`. The internal Android build uses an example package and debug signing identity. Public distribution remains deferred.

## Retained features through Part 6B.1

The owner accepted **Part 6B.1** on 26 December 2026 after all applicable physical checks and controlled live SMS tests passed on a Vivo V2061 running Android 12. See the [acceptance report](GuardME_Part6B_1_Restoration_Report.md) and [recovery tag](https://github.com/ItzzyChanie/GuardME/tree/part-6b1-accepted).

- **Home** uses compact cards and SOS spacing, a bouncing arrow to Safety Analytics, a right-aligned Guardian badge and responsive tiles for narrow screens, dark mode and enlarged text.
- **Settings** explains Android and Vivo standby limitations, opens app settings and reports notification restrictions. Home refreshes SMS readiness manually and on resume. Permission, default SIM, carrier and service details may be unavailable. The load reminder cannot verify balance, promos or delivery.
- **Emergency controls** retain manual, shake, widget and Quick Settings activation. The guarded shake countdown respects sound settings. A bounded pre-submission service check never retries a message. Per-recipient results distinguish submission from delivery and reconcile late receipts.
- **Emergency text** begins `GUARDME SOS! I need help. Call me now.` and includes a timestamp and available location details or an unavailable notice. Android checks one segment and at most 155 GSM units. No links are included.
- **Send Test SMS** requires Test Mode off, an eligible contact and confirmation of possible charges. It opens a location-free Android Messages draft for manual sending. It bypasses no consent checks and never increments Alerts Sent.

Continuous background monitoring is not guaranteed. Android 13+ notification prompts remain unverified on this Android 12 device. No phone-state permission was added. Voice detection, hard-fall detection and automatic background dispatch remain experimental and excluded. Public distribution remains deferred pending signing, package identity, SMS policy, privacy, provider configuration and wider device testing.

The owner accepted [Part 6A](https://github.com/ItzzyChanie/GuardME/tree/part-6a-accepted) and [Part 6B](https://github.com/ItzzyChanie/GuardME/tree/part-6b-accepted) on the Vivo V2061 on 26 December 2026. See the [finalization report](GuardME_Part6A_6B_Finalization_Report.md).

Use **Check in** or **Safe Arrivals** on Home to record an encrypted local timestamp without GPS, contact notifications or SMS. Emergency SMS requires cellular service and sufficient credit or active SMS benefits. Alerts Sent counts each retained production event once after a successful Android send callback. Delivery is separate. Check Recent Alerts for late results. GuardME does not automatically resend.

Part 5 is closed. Its recovery point is [part-5g-accepted](https://github.com/ItzzyChanie/GuardME/tree/part-5g-accepted).

The owner accepted [Part 5G](GuardME_Part5G_Report.md) on the Vivo V2061 on 24 December 2026, including the updated UI. Public distribution remains on hold. See the [engineering handoff](GuardME_Part5C_Handoff.md) for local map configuration.

**Production SOS can send real SMS.** Follow the [accepted emergency behavior and testing precautions](GuardME_Part4_Handoff.md). The simulation instructions below describe historical builds.

## Historical Part 2 instructions

GuardME currently prepares a simulated SOS on Android. **SOS never contacts
anyone.** It cannot be relied on for emergency notification.

1. Open **Contacts** and add the trusted contacts you want available in SOS.
2. Tap **SOS**. Cancel during the three seconds or while preparation continues.
3. Review the eligible count and optionally expand the message. This can reveal
   real coordinates on screen. Close SOS to discard the in-memory attempt.
   Home's saved **Test mode** affects the separate Contacts dialer shortcut.
   Keep it on during testing. SOS always uses the simulation dispatcher.

## Part 2 accepted on December 18, 2026

The project owner confirmed that all manual acceptance tests passed on
their physical Android phone. Coverage included countdown cancellation,
repeated activation, recipient selection, GPS and permission changes,
offline fallback, navigation, minimization, restart and Part 1 contact
regression. The checks below describe how to repeat the tests.

**Known limitations.** Acceptance covers one Android device and simulated
dispatch. GuardME does not send SMS, verify delivery, monitor in the
background or track movement. The map link is a snapshot. Cached or
approximate positions may differ substantially from the user's location.

## Part 2 location policy

With a selected contact, a one-shot foreground lookup runs alongside the
countdown. Without permission, finish without coordinates. Choose **Allow
location for next SOS** or change Android app permissions, then retry. There
is no automatic permission prompt. No contacts means no location request.

SafetyLocation defaults to a six-second total lookup budget, allowing up to
three extra seconds for a new fix. It checks last-known data in parallel.
Fresh readings may be up to 30 seconds old. Older readings and last-known
results are labeled cached and discarded after five minutes. This gives a
rough fallback indoors, but a moving commuter may already be far away.
Reported accuracy must be positive and at most 5 km to allow approximate
access while filtering very broad fixes. Mock, future and invalid fixes are
ignored. Access precision and measured accuracy are separate. Coordinates
are static. Opening a map elsewhere may require data. Times use UTC.
SMS length and Unicode (including ±) may require multiple segments in Part 3.

Before simulation, re-read encrypted settings (three-second timeout) and
retain only eligible, unchanged ID/number pairs from activation. No payload
is persisted. Back, dismissal, hiding or pausing cancels pending work.
Restart never resumes an attempt. This is a foreground workflow only.

## Part 2 checks on a physical phone

1. Enable Test mode. Temporarily exclude all contacts. Tap SOS. Expect a
   setup action after three seconds, no dispatch and no GPS prompt.
2. Include one contact, then multiple. Repeat SOS and compare each count to
   Home. Preview the manual UTC alert and verify **No SMS sent**. Neither
   Messages nor Phone should open. No contact numbers should appear.
3. Tap SOS rapidly. Expect one sheet. Cancel at 3, 2 and 1 on separate
   attempts. Wait ten seconds each time. No result should appear.
4. Try Android Back during countdown. Reopen SOS and minimize immediately.
   Return after ten seconds. Expect cancellation, never a resumed result.
   Close and force-stop after cancellation. Reopen to Home with no pending SOS.
5. With device location on, deny permission, then test approximate and
   precise access separately in Android Settings > Apps > GuardME >
   Permissions > Location. Start a new attempt each time. Denial should
   give a location-free preview. Check the access label, accuracy and map
   coordinates when a fix is obtained. Check that a grant does not retry SOS.
6. Turn device location off. Expect a settings action and location-free
   preview. Restore location, disable Wi-Fi and mobile data and repeat.
   Expect a fix, labeled cache or location-free preview without network errors.
7. With weak reception, cancel after countdown while still preparing. Repeat
   and wait. Expect a cached age and accuracy or no coordinates if a fresh
   fix is unavailable. No unbounded spinner. Restore original settings,
   connectivity and contact selections. Repeat the contact checks below.

For local development, run `flutter test --concurrency=1` and `flutter run -d <device-id>` with a physical Android phone connected over USB.

## Part 1 contact checks on Android

Use the same app ID and signing key as the installed build. For a data-preserving
update, build with `flutter build apk --debug --no-pub` and use
`adb install -r build/app/outputs/flutter-apk/app-debug.apk` with one authorized
phone. If Android rejects the update, stop and check the signing key and version.
Do not uninstall or clear data.

1. Open GuardME, enable **Test mode**, and check existing contacts. Names and
   selections should remain. Philippine mobile numbers should display as +639
   followed by nine digits. If empty, Contacts offers an add action.
2. Turn off Wi-Fi and mobile data. Try a blank name, an incomplete 09 number
   and a very long phone number. Save should leave the form open with errors.
3. Add a temporary contact using a number you control. Tap Save twice quickly.
   Expect one row and one additional selected recipient on Home.
4. Try adding that number again using +639, 639, spaces or hyphens. Each
   equivalent form should be rejected. Cancel and reopen the editor.
5. Edit the temporary name and turn off **Include in SOS**. Expect one updated
   row and the original Home count. With zero selected, Home offers setup.
6. Switch tabs, minimize, force-stop and reopen offline, then restart the
   phone and unlock it. The edited name and exclusion should survive each step.
   Repeat after an in-place update to check upgrade persistence.
7. With **Test mode** on, open SOS and cancel the countdown. Expect no external
   app to open. Leave live actions alone.
8. Remove only the temporary contact. Cancel first and verify it remains.
   Confirm removal and reopen to verify it stays gone. If it was the only
   contact, expect the empty state.

Contacts and mode share one encrypted app-private settings record. On first
read, older entries receive random IDs. Fix invalid or duplicate entries before
using them for SOS. A structurally unreadable record blocks loading and offers
retry to avoid overwriting data. There is no cloud recovery. Uninstalling,
clearing data or losing encryption keys can make contacts unrecoverable.
Encryption does not hide details on an unlocked screen or protect data handed
to other apps in live mode. Validation checks syntax only, not reachability.

## Stitch preview

Home opens first for quick access to SOS. Tap SOS to start a cancellable three-second countdown. The Settings preview does not change this timer. Monitoring, detection, siren, discreet mode and SMS switches are inactive previews.

The map, nearby places, safety scores, alerts, analytics and profile use sample data. Monitoring is inactive. Account screens do not accept credentials. Reports are discarded when the form closes. Hotline shortcuts, directions and premium services are previews.

Scroll down in **More** to find **Design previews**. The two Home designs differ in the safety tip. Stitch project `8988888962185297581` contains these screen references.

| Stitch title | Where to open it | Screen ID |
| --- | --- | --- |
| Guardly Home Optimized | Home | `fcdbd2f5bae44c0f974be3c7fb220515` |
| Guardly Home Optimized | More → Alternate Home | `10670242588556321586` |
| Safety Map | Map | `f00d6f5cf31c4f738a63cadb733d64a4` |
| Report Danger Form | Map → Report Danger | `f43ad29f097149c8ac891c27281db723` |
| Emergency Contacts | Contacts | `58243db9f93b4b1288274af1b86b9d9d` |
| Safety Guides | Tips | `ab75b0b7f4d04bf495844d522fd25f46` |
| Menu & Settings | More | `ad4bbbb38f6d434e9b3df0499b4b3ead` |
| Safety Settings | More → Settings | `d4b2eaf01c9543be87c237281e64e07d` |
| Guardly Registration | More → Registration | `eee18441af2343689144bbbf256ebfe8` |
| Guardly Login | More → Login | `0a0923f1ee024a36b2a522117aab33d0` |
| Guardly Login Variant | More → Login variant | `dd350e232c9b49278de167e31785f9e2` |
| Onboarding: AI Protection | More → Onboarding → 1 | `7208c2c4aa4540d6bfc52c6e07b10288` |
| Onboarding: Safety Maps | More → Onboarding → 2 | `57c96ba24065473899ef67a37627838e` |
| Onboarding: Emergency SOS | More → Onboarding → 3 | `553d6c559b77403fad72ef6efac986ea` |
| Onboarding: Voice Detection | More → Onboarding → 4 | `4fde21a21cb7401f893f2f3c06979b44` |
| Onboarding: Fall Detection | More → Onboarding → 5 | `424366f63d2147f0a5ffa9777216ba2c` |
| Onboarding: Safety Circle | More → Onboarding → 6 | `4c5ea8b4dbc84cdbb40f4ce8b38b2a90` |
