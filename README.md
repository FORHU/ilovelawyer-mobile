# iLoveLawyer mobile

Flutter client for Android and iOS. Guests can write their own story, choose optional evidence, review the draft, or explore a fictional rental-deposit case. The native app signs clients in to the selected KR, PH or UK market and loads their real cases from the configured API. Account, case and policy navigation stays inside Flutter. Browser previews use public screens; the native session API accepts mobile clients.

## Run a connected native build

Use the backend branch `feat/native-client-tenant-session` or a deployment containing its native authentication routes. Supply the API origin without `/api`. The Debug Android emulator can reach an API bound to the host loopback at `10.0.2.2`; other environments require HTTPS (debug localhost is supported for simulators). `CLIENT_WEB_TIER` accepts `dev` or `production` and selects the matching file-proxy origin for retrieving originals. Deploy the API first and ensure each website's `/files/<token>` route points to that same API environment. A missing API origin leaves the examples usable and signing in reports a configuration error.

```sh
flutter pub get
flutter run -d emulator-5556 --dart-define=MOBILE_API_ORIGIN=http://127.0.0.1:48731 --dart-define=CLIENT_WEB_TIER=dev --dart-define=MOBILE_LOCAL_FILE_PROXY=http://127.0.0.1:48737
```

For the disposable Android setup, select the QA emulator and use `adb reverse tcp:48731 tcp:48731` for the API, `adb reverse tcp:48736 tcp:48736` for signed storage transfers and `adb reverse tcp:48737 tcp:48737` for the file proxy. Release builds always use the selected tenant’s HTTPS web origin for originals.

Signup, email-code verification and password recovery use native forms. On KR and UK, **Get started** opens the guided introduction. PH opens registration. The draft and file selections stay in app memory through sign-in. **Save to my cases** carries the reviewed story into the case form. Creating the case starts uploading its selected evidence through Documents. Closing the process before saving discards an unsaved draft. The signed-in experience supports case creation, case overview, linked originals, folders, moving files, and a multi-file upload queue with individual status and retries. KR and UK provide in-app voice intake and lawyer workflows. PH uses the manual case flow.

## Android internal testing

Set `MOBILE_API_ORIGIN` to the tester-accessible HTTPS origin running the native session and case APIs. Set `CLIENT_WEB_TIER` to `dev` or `production` to match its client file proxy. Supply the four `ANDROID_UPLOAD_*` environment variables through your release environment: `ANDROID_UPLOAD_STORE_FILE` (absolute path to the existing upload keystore), `ANDROID_UPLOAD_STORE_PASSWORD`, `ANDROID_UPLOAD_KEY_ALIAS` and `ANDROID_UPLOAD_KEY_PASSWORD`. A build with no signing variables produces an unsigned bundle for local inspection. A partial signing configuration fails the build.

From PowerShell, with the release environment loaded and the next available Play version code in `PLAY_VERSION_CODE`, run:

```powershell
flutter build appbundle --release --build-number=$env:PLAY_VERSION_CODE --dart-define=MOBILE_API_ORIGIN=$env:MOBILE_API_ORIGIN --dart-define=CLIENT_WEB_TIER=$env:CLIENT_WEB_TIER
```

The output is `build/app/outputs/bundle/release/app-release.aab`. Compare its certificate (`keytool -printcert -jarfile` followed by the bundle path) with the upload certificate in Play Console before uploading. The package for the existing Play listing is `com.forhu.ilovelawyer`.

### GitHub Actions

**Flutter CI** checks pull requests and pushes to `main`. To release to internal testers, open **Actions → Deploy Dev → Run workflow**, select `main`, and click **Run workflow**. This tests, signs and publishes the Android bundle to the real internal testing track. The build assigns a version code and passes the signed artifact and checksum directly to the publish job. The run summary records the source, version and AAB checksum. If publishing fails, **Re-run failed jobs** retries the previously built bytes. A new full build gets a fresh version code.

The `android-signing` environment supplies `ANDROID_KEYSTORE_BASE64`, the three `ANDROID_UPLOAD_*` password and alias secrets, the secret `MOBILE_GOOGLE_SERVER_CLIENT_ID` (the API's Web OAuth client ID, the same value as its `GOOGLE_CLIENT_ID`), and the variables `MOBILE_API_ORIGIN`, `CLIENT_WEB_TIER`, `MOBILE_TURNSTILE_SITE_KEY` (the client website's Turnstile site key), `SENTRY_DSN` (optional, the Sentry project's DSN for crash reporting) and `ANDROID_UPLOAD_CERT_SHA256` (uppercase hexadecimal fingerprint from the Play upload certificate). The `play-internal` environment supplies `PLAY_SERVICE_ACCOUNT_JSON` for a publisher authorized for this app. Restrict both environments to `main`. Signed artifacts expire after 14 days.

### Push notifications

Pushes come from the API's `PushSvc` (FCM) through one Firebase project per tier, the same project as the API's `FIREBASE_SERVICE_ACCOUNT_BASE64`. Pass its values with `--dart-define=FIREBASE_API_KEY=…`, `FIREBASE_PROJECT_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_ANDROID_APP_ID` and `FIREBASE_IOS_APP_ID` (Project settings → Your apps; the Android app is `com.forhu.ilovelawyer`, the iOS app is the Runner target's bundle ID, `com.ilovelawyer.ilovelawyerMobile` today). Without them push stays off, which is the case for tests and local runs. A signed-in phone registers at `PUT /client/push-devices` and subscribes to its market's topic (`kr-clients`, `uk-clients`, `ph-clients`); signing out removes it. iOS also needs the APNs key uploaded to the Firebase project and the Push Notifications capability on the App ID.

### Crash reporting

Pass `--dart-define=SENTRY_DSN=<dsn>` to report crashes and unhandled errors to Sentry, tagged with the `CLIENT_WEB_TIER` environment. Without it Sentry stays off, which is the case for tests and local runs. Reports carry no PII, screenshots, view hierarchy or request bodies.

## Project layout

- `lib/app/` owns startup, session-sensitive navigation and tenant-aware Flutter routes.
- `lib/design_system/` and `lib/l10n/` own the Material 3 theme, typography and translated strings.
- `lib/features/landing/` isolates the fictional sample from signed-in case data.
- `lib/features/session/` and `lib/core/network/` own native sign-in, refresh rotation, secure session storage and authenticated JSON transport.
- `lib/features/cases/` owns the case repository, forms, list and overview.
- `lib/features/documents/` owns document metadata, folders and transfers. Direct storage transfers use a separate HTTP client.

## Verify

```sh
flutter analyze
flutter test
flutter build web --release --no-web-resources-cdn
```

Open the design preview with `flutter run -d chrome`. The opt-in local API tests require the isolated QA services documented in the office implementation record. Run them only against the synthetic fixture stack. Installed-device acceptance, production signing and store distribution are separate from a local test build. Brand fonts Inter and Libre Caslon Text are bundled with their OFL licenses under `assets/fonts`.
