# Design

## Context

- **Signing.** `android/app/build.gradle.kts` signs the `release` build type with `signingConfigs.getByName("debug")`, under Flutter's TODO. No release keystore exists on the development Mac, and `android/key.properties` doesn't exist. `android/.gitignore` already ignores `key.properties`, `**/*.keystore` and `**/*.jks`. The root `.gitignore` ignores none of them. The Flutter Gradle plugin (3.50.1) turns on R8 minification and resource shrinking for `release`, and creates `profile` from `debug`, so profile builds keep the debug key.
- **Firebase config is compiled in.** `connectFirebase` (`lib/account.dart`) reads `FIREBASE_PROJECT_ID`, `FIREBASE_APP_ID`, `FIREBASE_API_KEY` and `FIREBASE_SENDER_ID` from Dart defines, which `--dart-define-from-file=firebase-client.local.json` supplies. With no defines it calls `Firebase.initializeApp()`, which fails because there is no `google-services.json`, and the app shows "Firebase configuration is unavailable". Every APK built with the local file therefore carries `pawisdom`'s client config, and an APK built without it can't do anything.
- **App Check.** Release builds activate `AndroidPlayIntegrityProvider`. Other builds activate the debug provider, with an optional `APP_CHECK_DEBUG_TOKEN` define. The README suggests putting that define in `firebase-client.local.json`, so the token could reach a release build's inputs.
- **Live `pawisdom` state** (read-only, 2026-12-14):
  - One Android app, `dev.diskard.pawisdom`, with **no SHA certificate fingerprints** registered.
  - Auth and App Check settings couldn't be read: this Mac's gcloud account isn't the owner's. Email/password sign-up is assumed to be on, because the owner created their account from the app, and accounts may have been added during the emulator device checks.
- **History.** `git log --all` shows no committed API key, Firebase app ID, project number, keystore, `key.properties`, `google-services.json` or local config file. CI gets no secrets.
- **Official docs read on 2026-12-14:**
  - **Firebase App Check, Play Integrity provider** (firebase.google.com/docs/app-check/android/play-integrity-provider):
    - The provider "supports Android apps that are published on Google Play, outside Google Play, or both."
    - Setup:
      - In Play Console, select or add the app, then use Release → App integrity → Play Integrity API → **Link Cloud project** to link the Firebase project. You must be an Owner of the project.
      - Register the app in App Check with the signing certificate's SHA-256.
    - Advanced settings for apps "exclusively outside Google Play": `PLAY_RECOGNIZED` not required, `LICENSED` not required, and minimum device integrity **Device integrity**.
  - **Play Integrity** (developer.android.com/google/play/integrity/{setup,classic,verdicts}):
    - A Cloud project with the API enabled is mandatory. Linking it in Play Console is needed only for extra configuration, reporting and quota increases.
    - "Apps exclusively distributed outside of Google Play … have to specify their Google Cloud project number" in each request.
    - Sideloaded installs are `UNLICENSED`.
    - On Android 13+, unlicensed apps don't get `MEETS_BASIC_INTEGRITY` or `MEETS_STRONG_INTEGRITY`, but they still get `MEETS_DEVICE_INTEGRITY`.
    - The default quota is 10,000 requests a day.
  - **Firebase AI Logic App Check** (firebase.google.com/docs/ai-logic/app-check):
    - It was auto-enforced on 2026-11-02.
    - Enforcement can be postponed only until **2027-01-21**: "Firebase will automatically re-enforce App Check and it can't be unenforced."
  - **Debug provider:** "do not ship your debug token or debug build in production builds."
  - **Identity Platform `Config`** (docs.cloud.google.com/identity-platform/docs/reference/rest/v2/Config):
    - `client.permissions.disabledUserSignup`: "end users cannot sign up for a new account … through any of our API methods."
    - Whether the console's User actions toggle needs the Identity Platform upgrade isn't stated. Upgrading caps a Spark project at 3,000 daily active users.
  - **Android developer verification** (developer.android.com/developer-verification):
    - It started on 2026-09-30 in Brazil, Indonesia, Singapore and Thailand. The Philippines isn't listed.
    - It expands "globally for all apps on certified Android devices in 2027."
    - Developers register package names by "providing the APK signed with your private key." "If you lose your signing key you won't be able to register your packages."
    - ADB installs are exempt. A Play Console account can register apps distributed outside Play.

## Goals / Non-Goals

**Goals:**
- A release build is either signed with the one release key or fails, on every machine and in any future CI.
- What gets checked is the artifact itself. The check inspects the built APK, so no build flag or naming convention can be trusted by mistake.
- Every live-infrastructure step is an explicit owner action with a stated verification, not a side effect of the build.

**Non-Goals:**
- The runtime "connect your Firebase project" feature, the GitHub Actions release workflow and the in-app updater. Only the constraints they must meet are recorded below.
- Google Play distribution, Play App Signing and AAB uploads.
- App Check enforcement for Firestore or Auth, limited-use tokens, and API key restrictions.
- Issue #15 and any change to the AI integration's behaviour.

## Decisions

### Signing configuration: `key.properties`, overridable for CI, fail-closed
- `build.gradle.kts` reads `android/key.properties` by default, or the file named by the `PAWISDOM_KEY_PROPERTIES` environment variable.
  - The file holds `storeFile`, `storePassword`, `keyAlias` and `keyPassword`.
  - A relative `storeFile` resolves against the properties file's own folder, and a leading `~/` expands to the home folder.
- The `release` signing config exists only when all four values are set and the keystore file exists. Otherwise `release.signingConfig` is null.
- A `checkReleaseSigning` task runs before `preReleaseBuild`. It fails with the specific problem and the path, and never prints a value.
  - A failure in a task rather than at configuration time lets `flutter build apk --debug` and CI keep working with no key.
  - Attaching the check to `preReleaseBuild` covers `assembleRelease`, `bundleRelease`, `flutter build apk|appbundle --release` and `flutter run --release`.
- Alternatives considered:
  - Backlogium's pattern: environment variables first, then `local.properties`, and the release left unsigned when unset. It fails later and less clearly (an unsigned APK), and it splits config across two sources.
  - Throwing at configuration time. That breaks every debug and CI build that lacks the key.
  - Keeping the debug fallback for `flutter run --release`. That is exactly the silent fallback the issue forbids.
- The environment variable lets CI write a temporary `key.properties` under `$RUNNER_TEMP` without touching the checkout. It also lets this change verify the pipeline with a throwaway key, without creating `android/key.properties`.

### The release key
- **Format:** one RSA 4096 key in a PKCS12 keystore, alias `pawisdom`, valid for 10,000 days (about 27 years, past Google Play's 2033 minimum in case the app is ever listed there). PKCS12 uses one password for both the store and the key, so `key.properties` repeats it.
- **Storage:** outside the repository, under `~/.config/pawisdom/release/`, with `key.properties` beside it at mode 600. The owner points `android/key.properties` or `PAWISDOM_KEY_PROPERTIES` at it.
- **Creation:** `tool/create_release_key.sh` reads the password twice without echoing it, and passes it to `keytool` through `-storepass:env`, so it never appears in arguments or output. The tool:
  - refuses to overwrite an existing keystore or properties file
  - writes the properties file at mode 600
  - prints the SHA-256 and SHA-1 fingerprints and the backup steps
- The owner runs it. The key is never created by an agent or in CI, so its password exists only with the owner.
- **Backup:** two independent copies of the keystore plus its password.
  - The password manager entry holds the password, with the keystore attached.
  - An offline encrypted copy, such as an encrypted disk image on a USB drive, holds the keystore, and the password is kept separately.
  - Restore is tested once by building with `PAWISDOM_KEY_PROPERTIES` pointing at a restored copy and running the release check.
- **Recovery and compromise:**
  - A lost key can't be recovered. Installed releases can't be updated, so each device has to uninstall and reinstall. Local state and Health Connect grants are lost, but Firestore data remains. App Check needs the new fingerprint, and Android developer verification can't register the package.
  - If the key is compromised, rotate it with APK Signature Scheme v3.1 (`apksigner rotate`, then sign with the lineage), register the new fingerprint, and update `android/release-certificate.sha256`.
    - Devices on Android 9+ accept the rotated signer.
    - Devices on API 24–27 keep verifying the original signer through the v2 signature.
- **Recorded fingerprint:** `android/release-certificate.sha256` holds the SHA-256 fingerprint, which is public, as uppercase hex without colons.
  - The release check reads it.
  - The README shows it so anyone can check a download with `apksigner verify --print-certs`.
  - The future updater relies on Android's same-signer rule and can also compare against it.

### Release check and build wrapper
- **`tool/check_apk.sh <apk> [--public|--personal] [--cert <sha256>]`:**
  - It verifies the APK with `apksigner`. It requires exactly one signer, whose SHA-256 must equal `--cert` or the committed file, and it rejects `CN=Android Debug`. It checks the package with `aapt2`.
  - It unpacks the APK to a temporary folder, because deflated entries hide strings from a plain `grep`. Then it scans every entry for:
    - a Google API key (`AIza` plus 35 characters)
    - a Firebase Android app ID (`1:<10+ digit project number>:android:<16+ hex>`; the emulator's demo ID has a 9-digit number, and Dart packs strings back to back, so a looser pattern matches it)
    - the exact local values of `jev.apiKey` in `local.properties`, `TYPESAFE_API_KEY` in `typesafe.local.json`, and `APP_CHECK_DEBUG_TOKEN` and `FIREBASE_API_KEY` in `firebase-client.local.json`, when those files exist
  - Matches are reported by name and APK entry, never by value.
    - `--public` fails on any Firebase pattern.
    - Both modes fail on a Jev key or a debug token.
    - `--personal` reports the Firebase project it found as a warning, so the owner knows the file is personal.
- **`tool/build_release.sh personal|public [flutter args…]`:**
  - `personal` requires `firebase-client.local.json` and builds with it. `public` builds with no defines.
  - Both run the release check in the matching mode and copy the APK to `build/release/pawisdom-<version>+<code>-<personal|public>.apk` with a `.sha256` file.
  - `public` exists so the future workflow and the scan's negative control share one path. Publishing stays blocked by the spec.
- **Alternatives considered:**
  - Gradle product flavors with separate application IDs. They need a second Firebase app registration and a second Health Connect grant. The two flavors install side by side and confuse updates. The distinction also disappears once Firebase config moves to runtime.
  - A `PAWISDOM_CHANNEL` Dart define. It labels the build but can't prove what is inside it. Scanning the artifact can.

### Debug tokens never reach a release
`connectFirebase` reads `APP_CHECK_DEBUG_TOKEN` only in the non-release branch of a `kReleaseMode` constant, so AOT compilation should drop it from release builds. The release check enforces this whichever file the define comes from. The verification builds a release with a canary token and confirms that the token is absent. If it turns out to be present, the read moves behind an `if (!kReleaseMode)` guard. That is the only Dart change this design allows.

### Play Integrity for a sideloaded APK
- **Code:** no change. Release builds already use `AndroidPlayIntegrityProvider()`, and the Firebase SDK sends the Firebase project's number.
- **Owner setup for `pawisdom`:**
  1. Add the release SHA-256 to the Android app (`firebase apps:android:sha:create`).
  2. In App Check → Apps, register Play Integrity with that fingerprint. Under advanced settings choose the outside-Google-Play preset: `PLAY_RECOGNIZED` not required, `LICENSED` not required, and minimum **Device integrity**. Strong integrity is opt-in and meant for Play-only apps.
  3. Enable the Play Integrity API. Try the Android docs' route first: enable it in the `pawisdom` Cloud project's console. It's free and reversible, and it doesn't need Play Console. If App Check still rejects the release build on the owner's phone, follow Firebase's documented route: create a Play Console developer account (one-time US$25), add the app without publishing it, and link `pawisdom` under App integrity.
- **Verification:** on the owner's physical phone, because emulators don't get `MEETS_DEVICE_INTEGRITY`. With the Jev key removed, a line must come back `via gemini-3.1-flash-lite`.
- Keep the default 1-hour token TTL, and leave limited-use tokens off. Ten thousand requests a day is far above one person's use.
- Delete App Check debug tokens that are no longer in use. Any build holding one can call AI Logic on `pawisdom`.

### Owner-only `pawisdom`
- **Exposure found:**
  - The client config is extractable from any personal APK. If sign-up is on, anyone holding the API key can create accounts through the REST API, store data under their own UID and, from a genuine installed APK, use the Gemini fallback on `pawisdom`'s Spark quota and terms.
  - Accounts added during earlier device checks may still exist.
  - Registered debug tokens let any build pass App Check.
  - Nothing is exposed through git or CI.
- **Owner actions:**
  - Turn off **Enable create (sign-up)** under Authentication → Settings → User actions, which is `client.permissions.disabledUserSignup`. If the console offers it only after the Identity Platform upgrade, stop and decide first, because the upgrade caps Spark at 3,000 daily active users.
  - Delete every account other than the owner's.
  - Prune debug tokens.
- **Owner access:**
  - Signing in isn't account creation, so the owner's account keeps working.
  - A new account for the owner is added in the console (Authentication → Users → Add user).
- **App:** no UI change. The sign-in screen already shows the SDK's error, so **Create an account** reports the refusal.
- Alternative considered: hiding **Create an account** in personal builds. That isn't a security control, the server switch is. Independent deployments still need the button to create their first account.

### Independent deployments
- `docs/release.md` and the README describe the complete setup for someone else's own project and key:
  - create a project
  - turn on email/password
  - create Firestore and deploy `firestore.rules`
  - register `dev.diskard.pawisdom` with their certificate
  - enable Firebase AI Logic (Gemini Developer API) with monitoring off
  - App Check as above
  - create their account, then turn sign-up off
  - write `firebase-client.local.json` and `key.properties`, then build with `tool/build_release.sh personal`
- `pawisdom` appears only as the owner's example.

### Distribution
- **Now:** personal builds only.
  - Install them with `adb install` or a direct file transfer to the owner's phone.
  - Never attach them to GitHub releases, issues, PRs, chats or shared drives.
  - Uninstall the debug build first, because its signer differs.
- **Runtime Firebase connection:** a separate change (`feature`, minor), and the gate for any public APK (spec: "Public releases require a runtime Firebase connection"). Reasons:
  - It's a user-facing capability with its own screens, storage, validation, account and data semantics, and per-project App Check.
  - It doesn't depend on signing.
  - Bundling it here would hold the owner's personal release behind a large feature.
  - Its main open question is how other people's projects attest the owner-signed APK. Firebase's documented route links projects through the app's Play Console entry, and Play allows at most five linked projects, so that doesn't scale. The outcome of step 3 above shows whether enabling the API in each Cloud project is enough. Otherwise the choices are Jev-only for others, a user-supplied debug token, or building from source.
- **Constraints for the future GitHub Actions release:**
  - It triggers on `v*.*.*` tags reachable from `main`.
  - It runs in a protected `release` environment that requires the owner's approval, and it holds only the base64 keystore and the `key.properties` fields.
  - It writes `key.properties` under `$RUNNER_TEMP` and sets `PAWISDOM_KEY_PROPERTIES`.
  - It runs `tool/build_release.sh public` with `--build-name`/`--build-number` derived from the tag, so the version code always increases.
  - It publishes the APK with a `.sha256`.
  - It needs a `ci-workflow` delta, because the "Isolated checks" requirement keeps secrets out of CI today.
- **Constraints for the future in-app updater:**
  - It checks the package name, a higher version code, the `.sha256` asset and the installed signer, as Backlogium does.
  - It needs `REQUEST_INSTALL_PACKAGES`.
  - Android itself rejects an update from another signer.
- **Android developer verification:** before it reaches the Philippines in 2027, the owner registers as a developer and registers `dev.diskard.pawisdom` with an APK signed by this key. A Play Console account covers this and the Play Integrity link in step 3.

## Risks / Trade-offs

- [The release key or its password is lost] → Two backups in different places, a tested restore and a recorded fingerprint. Recovery means reinstalling on every device.
- [`key.properties` holds the password in plain text] → Keep it outside the repository, at mode 600, on a FileVault disk. Future CI keeps it in a protected environment secret.
- [Play Integrity needs Play Console linking after all] → The fallback route is documented, and Jev keeps answering meanwhile. The owner must finish before 2027-01-21, or the release build's Gemini fallback stops.
- [The sign-up toggle needs the Identity Platform upgrade] → The owner decides before upgrading. Until then, the personal APK stays private, which keeps the API key private.
- [The scan misses a value stored in an unexpected encoding] → Positive control: the check must find `pawisdom`'s key and app ID in a personal build. The public gate also means no public build is made with config at all.
- [The scan flags a key that a dependency embeds] → Negative control: a build with no config must pass. Investigate any match before allowlisting it.
- [R8 strips a class the Health Connect client or a Firebase plugin loads reflectively] → The emulator smoke test and the phone checks exercise both. Add keep rules if needed.
- [The first release install wipes local state] → Notes are in Firestore and reload after signing in. Grant Health Connect again. The docs say so.

## Migration Plan

1. Land the Gradle change, the tools and the docs. Debug builds and CI are unchanged.
2. The owner creates the key with `tool/create_release_key.sh`, backs it up, tests a restore, and commits `android/release-certificate.sha256`.
3. The owner registers the fingerprint and Play Integrity in `pawisdom`, turns sign-up off, and removes stray accounts and debug tokens.
4. Build with `tool/build_release.sh personal` and check it. Uninstall the debug build, install the release on the phone, and run the device checks.

Rollback: reverting the Gradle change brings back debug signing, and the release key is unaffected. Every live Firebase change can be undone in the console.

## Open Questions

- Does enabling the Play Integrity API in `pawisdom`'s Cloud console satisfy App Check without Play Console? The owner's phone test answers it, and either route uses the same tasks.
- Does the console's sign-up toggle need the Identity Platform upgrade? The owner checks it while doing the owner tasks.
