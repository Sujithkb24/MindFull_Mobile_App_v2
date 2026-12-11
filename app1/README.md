# MindFull Flutter app (Android)

Built from the "MindFull Flutter Mobile App Technical Implementation Document" and the backend updates
(campus contact SJCE Mysore, Hindi/Kannada instruments, extended crisis phrases, `assessmentDetails`
consent scope, minor handling, Kannada chat).

## Run

From PowerShell on Windows, with Flutter installed:

```bash
flutter create --org com.mindfull --project-name mindfull_app --platforms=android .
```

The generated project should use the Android manifest and `MainActivity.kt` from `android_overlay/`,
set `minSdk = 26` in `android/app/build.gradle.kts`, and apply the Google Services Gradle plugin.
Register Android package `com.mindfull.mindfull_app` in your Firebase project and place its
`google-services.json` at `android/app/google-services.json`.

Run the app on a physical Android phone on the same Wi-Fi as the backend PC:

```powershell
flutter pub get
flutter run -t lib/main_dev.dart --dart-define=FLAVOR=dev --dart-define=API_BASE_URL=http://<PC-IP>:8000/api/v1 --dart-define=USE_EMULATORS=false
```

Replace `<PC-IP>` with the PC's Wi-Fi IPv4 address. Run the core API with `--host 0.0.0.0`
and allow it through Windows Firewall on Private networks. The app defaults to emulator settings
when launched without `USE_EMULATORS=false`.

## Health Connect activity history

The Android activity dashboard reads steps, sleep, distance, active/total calories, workout
sessions, speed, heart rate and floors from Health Connect. No Google Fit API key or Google Cloud
setup is needed. Google Fit's Android APIs are retired; this app uses Health Connect instead.

Install or update Health Connect, connect the apps/devices that provide your fitness data, and
grant MindFull the activity permissions it requests. Android initially limits access to the last
30 days; choose **Allow and load history** in the app to request access to older records. Historical
metrics are read in monthly intervals and stored in the app's encrypted on-device database; choose
**All time** on the activity chart to view them. Tap **Sync Health Connect** to reload history
after granting access or updating the app. Newly added metrics are not uploaded to MindFull's
backend; the existing steps/sleep sync remains separate. Health Connect only exposes data that a
connected source has written there, so Google Fit-only records may need to be transferred first.
Google Fit Heart Points and Move Minutes do not have direct Health Connect records; the dashboard
shows recorded workout minutes instead.

## What changed because of the backend update

| Backend change | App behaviour |
|---|---|
| Campus emergency = SJCE Mysore, 1234567890 | Bundled in `assets/helplines.json`, refreshed from `GET /config/public`; shown in Get help, parent crisis notice, parent Support |
| Hindi and Kannada instruments (version 2) | `GET /assessments/instruments?lang=` is sent with the app language; cached per language; server text is shown as received |
| Extended crisis phrases (Hindi, Kannada, overdose) | Chat renders `answerType: crisis` with helplines + urgent counsellor request; assessments show the support sheet from `supportPrompt` |
| `assessmentDetails` consent scope | New "Individual answers to questionnaires" toggle in onboarding and Settings > Sharing (off by default, counsellor sees only bands unless on) |
| Minor handling: guardian can revoke later | A 403 `guardian_consent_required` or status `pending_guardian_consent` returns the student to the waiting screen; outbox pauses |
| Kannada chat enabled | Chat language chips include Kannada; session created with the app language |

## Structure

`lib/core` (config, network, storage with SQLCipher + outbox, auth/session state machine, support/helplines,
notifications, UI kit, l10n) and `lib/features` (auth, onboarding, mind, chat, games, activity, counselling,
call, parent, settings). Routing is a pure function of the session state (`redirectFor`), unit tested.

## Things to check before relying on it

- **Not compiled here.** Flutter was not available in the build environment, so run `flutter pub get`,
  `flutter analyze` and `flutter test` first. Plugin APIs (`health`, `lucide_icons_flutter`, riverpod 3)
  change between versions; fix any renamed members at the pinned versions.
- **Response field names** are tolerant guesses where the backend document leaves them open (document gap 9-11):
  `/auth/me`, call join (`peerId`), consent body (`{scopes:{...}}`), scope keys `parentWeekly`/`parentCrisis`.
  All DTO access is in `lib/core/data/repositories.dart` and the screens that parse maps.
- **Hindi and Kannada UI strings** (`lib/core/l10n/strings.dart`) are machine-quality drafts. Sensitive text
  (support, consent, crisis) needs review by a clinician/legal reviewer and a native speaker. Missing keys
  fall back to English.
- **Helpline numbers** must be confirmed with the institution. The campus number is the placeholder from the seed file.
- **Fonts** are not bundled (no network at build time); `fetch_fonts.sh` installs them. Until then the system serif is used.
- App Check uses the debug provider (APK for project use); register the debug token in Firebase.
- Dev manifest allows cleartext HTTP for the emulator; set `usesCleartextTraffic="false"` for production.
- Not implemented: in-call text chat, breathing audio, skeleton loaders, golden/integration tests.
