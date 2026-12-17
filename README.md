# GuardME

GuardME is an Android app for preparing an emergency text or opening the phone dialer.

1. Open **Contacts** and add the trusted contacts you want available in SOS.
2. Leave **Test mode** on to practice the countdown, cancellation, and simulated messaging and dialer flows.
3. In live mode, choose a contact after the countdown to open an SMS draft. Review it and tap **Send** in Messages. You can also open the phone dialer and place a call there.

Location is optional. GuardME checks for a recent location only during SOS and can prepare a message without it. The app keeps trusted contacts in encrypted local storage. The Messages and Phone apps handle sending and calling.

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

Home opens first for quick access to SOS. Tap SOS to start a cancellable three-second countdown. The Settings preview does not change this timer. The Test mode switch on Home controls the actual SOS and trusted contact handoffs.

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
