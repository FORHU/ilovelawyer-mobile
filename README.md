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
