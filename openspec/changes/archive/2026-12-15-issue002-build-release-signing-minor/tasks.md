# Tasks

## 1. Fail-closed release signing

- [x] 1.1 In `android/app/build.gradle.kts`:
  - read `android/key.properties`, or the file named by `PAWISDOM_KEY_PROPERTIES`
  - resolve a relative or `~/` `storeFile`
  - create the `release` signing config only when `storeFile`, `storePassword`, `keyAlias` and `keyPassword` are all set and the keystore exists
  - remove the debug-key fallback and Flutter's TODO
  - register `checkReleaseSigning` before `preReleaseBuild`

  With no properties file present, verify:
  - `flutter build apk --release` fails, naming the missing file, and `build/app/outputs/flutter-apk/app-release.apk` doesn't exist
  - a properties file without `keyAlias` fails, naming `keyAlias`
  - a properties file pointing at a missing keystore fails, naming the path
  - no failure prints a password
  - `flutter build apk --debug` succeeds

  (spec: "No signing properties", "Incomplete signing properties", "Keystore missing", "Debug build without signing")
- [x] 1.2 Add `key.properties`, `*.jks`, `*.keystore` and `*.p12` to the root `.gitignore`. Verify that `git check-ignore` matches `key.properties`, `android/key.properties`, `release.jks` and `android/app/release.jks` (spec: "Signing files in the working copy")
- [x] 1.3 Add `tool/create_release_key.sh [--dir <folder>]` (default `~/.config/pawisdom/release/`). It:
  - reads the password twice without echoing it, and requires at least 12 characters
  - runs `keytool -genkeypair` with RSA 4096, PKCS12, alias `pawisdom`, 10,000 days and `-storepass:env`
  - writes `key.properties` at mode 600 and prints the SHA-256 and SHA-1 fingerprints and the backup steps
  - refuses to overwrite an existing keystore or properties file

  Verify with a scratch folder and the password piped on stdin:
  - `keytool -list` shows alias `pawisdom` as RSA 4096
  - `key.properties` is mode 600
  - a second run exits non-zero and leaves both files unchanged (same checksums)
  - the output doesn't contain the password
- [x] 1.4 With a throwaway key from 1.3 and `PAWISDOM_KEY_PROPERTIES` pointing at it, run `flutter build apk --release`. Verify that `apksigner verify --print-certs` reports one signer whose SHA-256 matches the throwaway key and whose DN isn't `CN=Android Debug` (spec: "Release build with signing configured")
- [x] 1.5 Write the signing half of `docs/release.md`:
  - creating the key with the tool
  - where the key and `key.properties` live, and `PAWISDOM_KEY_PROPERTIES`
  - backup in two places and a restore test
  - recovery when the key is lost, and rotation with `apksigner rotate` when it is compromised
  - why one key must sign every release

  Verify that every command in it matches the tool's usage, as run in 1.3–1.4

## 2. Release check and personal/public builds

- [x] 2.1 Add `tool/check_apk.sh <apk> [--public|--personal] [--cert <sha256>]` as the design describes:
  - signer, package and debug-DN checks against `--cert` or `android/release-certificate.sha256`
  - unpacking, then scanning for the Firebase API key and app ID patterns
  - matching the exact local values of the Jev key, the debug token and the Firebase API key, reporting the name and APK entry only

  Verify against 1.4's APK:
  - it passes with the throwaway fingerprint
  - it fails with another fingerprint, showing both
  - it fails on `app-debug.apk`
  - its output never contains any local secret value (`grep -F` for each value finds nothing)

  (spec: "APK signed with another certificate")
- [x] 2.2 Add `tool/build_release.sh personal|public [flutter args…]`:
  - `personal` requires `firebase-client.local.json` and uses it; `public` uses no defines
  - it runs the check in the matching mode
  - it copies the result to `build/release/pawisdom-<version>+<code>-<mode>.apk` with a `.sha256` file

  Verify with the throwaway key:
  - `public` passes its public check (negative control)
  - the `personal` APK fails `--public`, naming the Firebase API key and app ID (positive control), and passes `--personal` with a personal-build warning
  - its file name ends in `-personal.apk`
  - `shasum -a 256 -c` accepts the checksum file

  (spec: "Public check on a personal build", "Public check on a build without configuration", "Build a personal release")
- [x] 2.3 Build a release with `--dart-define-from-file=firebase-client.local.json --dart-define=APP_CHECK_DEBUG_TOKEN=<random canary>` and the throwaway key. Verify with `tool/check_apk.sh --personal`, and a direct unpack-and-grep for the canary, that the canary is absent. If it is present, move the define read in `lib/account.dart` behind `if (!kReleaseMode)` and repeat until it is absent (spec: "Release build made with a debug token configured")
- [x] 2.4 Add the building, checking, installing and distribution sections of `docs/release.md`:
  - personal and public builds and what the check enforces
  - installing with `adb install`, and uninstalling the debug build first
  - never sharing a personal APK
  - public releases waiting for the runtime Firebase connection
  - constraints for the future GitHub Actions release and in-app updater
  - Android developer verification

  Verify that the documented commands are the ones run in 2.1–2.2

## 3. Firebase isolation, App Check and independent deployments

- [x] 3.1 Add the Firebase sections of `docs/release.md`:
  - registering the release fingerprint (`firebase apps:android:sha:create` / `sha:list`)
  - the App Check Play Integrity registration and its outside-Google-Play preset
  - enabling the Play Integrity API: the Cloud console first, Play Console linking if needed
  - the 2027-01-21 deadline
  - pruning debug tokens
  - turning sign-up off and the Identity Platform caveat
  - removing stray accounts
  - adding the owner's account in the console
  - monitoring off

  Verify that the read-only `firebase apps:android:sha:list` command runs as written against `pawisdom`
- [x] 3.2 Rewrite the README's "Use a Firebase project" section as steps for deploying on your own Firebase project with your own key, with `pawisdom` named only as the owner's owner-only project. Update the App Check "Release builds" bullet, link `docs/release.md`, and stop suggesting `APP_CHECK_DEBUG_TOKEN` for release builds. Verify that `git grep -n "debug keys\|getByName(\"debug\")" -- android README.md docs` finds nothing, and that every relative link in the README and `docs/release.md` points to an existing file

## 4. Integration checks

- [x] 4.1 Run the required checks:
  - `dart format --output=none --set-exit-if-changed .`
  - `flutter analyze`
  - `flutter test`
  - `flutter build apk --debug` with no `key.properties`
  - the Firestore rules check
  - `cd backend && npm ci && npm test`
  - `openspec validate issue002-build-release-signing-minor --strict`

  Verify that each one passes
- [x] 4.2 Run the device suite on an emulator (`firebase emulators:exec … 'bash tool/test_device.sh'`) and verify that every test passes
- [x] 4.3 Install the throwaway-signed personal APK from 2.2 on an emulator. Verify that it launches to the sign-in screen and logcat shows no `FATAL EXCEPTION`, `ClassNotFoundException` or `MissingPluginException` from the app. Then uninstall it. Play Integrity can't pass on an emulator, so this checks only the R8 build

## 5. Owner setup (each step needs the owner's explicit approval)

- [x] 5.1 The owner runs `tool/create_release_key.sh`, stores both backups, and tests a restore by running `tool/build_release.sh personal` with `PAWISDOM_KEY_PROPERTIES` pointing at the restored copy. Then commit `android/release-certificate.sha256`. Verify that `keytool -list -v` on the real keystore prints the same SHA-256 as the committed file (spec: "Signing continuity")
  Done 2026-12-15: the owner made the backups and restored a copy, which was byte-identical to the original. A personal build signed from the restored keystore, through a temporary key.properties pointing at it, passed the check against the committed fingerprint 42A7…9ED7.
- [x] 5.2 The owner sets up Play Integrity for `pawisdom`:
  - add the release SHA-256 to `dev.diskard.pawisdom`
  - register Play Integrity in App Check with the outside-Google-Play preset
  - enable the Play Integrity API in the Cloud console

  Verify that `firebase apps:android:sha:list` shows the fingerprint and App Check → Apps shows Play Integrity registered

  Done 2026-12-15: `sha:list` shows only the release SHA-256 (42A7…9ED7). The owner registered Play Integrity in App Check without PLAY_RECOGNIZED or LICENSED and with MEETS_DEVICE_INTEGRITY as the minimum, and enabled the Play Integrity API.
- [x] 5.3 The owner turns off account creation in `pawisdom`, deletes every account other than their own, and deletes unused App Check debug tokens. Verify in the console that the user list holds only the owner and the sign-up setting is off
  Done 2026-12-15: the owner turned sign-up off and deleted the unused App Check debug token. An auth export (counted, then deleted) showed one account, which the owner confirmed is theirs.

## 6. Release verification on the owner's phone

- [x] 6.1 Run `tool/build_release.sh personal` with the real key, and verify that the check passes against the committed fingerprint
- [x] 6.2 Uninstall the debug build and install the release with `adb install`. Sign in as the owner and verify that the journal loads. Then try **Create an account** with a new address, and verify that the app shows an error and the console lists no new user (spec: "Owner signs in", "Someone tries to create an account")
  Done 2026-12-15: the owner signed in on the release build and the journal loaded. **Create an account** showed an error, and the account list still held only the owner.
- [x] 6.3 Log a full workout, force-stop the app and reopen it. Verify that the workout is still there
  Done 2026-12-15: on the release build (0.1.0+3), the owner logged a workout, force-stopped the app and reopened it. The workout was still there.
- [x] 6.4 Import an Arboleaf `.xlsx` export, restart the app, and verify that the weights are still there
  Done 2026-12-15: on the release build (0.1.0+3), the owner imported an Arboleaf `.xlsx` export and restarted the app. The weights were still there.
- [x] 6.5 Grant Health Connect access, refresh connected workouts, restart the app, and verify that the session is still there
  Done 2026-12-15: on the release build (0.1.0+3), the owner granted Health Connect and refreshed connected workouts. The session was still there after a restart.
- [x] 6.6 With a Jev key saved, enter `Cable lateral raise 5kg 10rps (painful but no lingering aches)` and verify that it shows `via jev-1.14.0`
  Done 2026-12-15: on the release build (0.1.0+3), with a Jev key saved in the app, the owner confirmed the line shows `via jev-1.14.0`.
- [x] 6.7 Remove the Jev key and enter the same line. Verify that it shows `via gemini-3.1-flash-lite`. If App Check rejects it, link `pawisdom` in Play Console as `docs/release.md` describes and repeat (spec: "Sideloaded release build")
  Done 2026-12-15: the owner confirmed on their phone that the Gemini fallback answers in the sideloaded release with Play Integrity App Check.
- [x] 6.8 In airplane mode, verify that `Bench press 10kg 12x12rps` completes without a retry, and that `Bench press 10kg 12x12rps (easy)` offers **Retry interpretation** and completes after reconnecting
  Done 2026-12-15: on the release build (0.1.0+3) in airplane mode, the owner confirmed the plain line completed and the `(easy)` line offered **Retry interpretation**, which completed after reconnecting.
- [x] 6.9 Build the next personal release with a higher `--build-number` and install it over the first with `adb install -r`. Verify that it installs as an update and the owner stays signed in with Health Connect access intact (spec: "Update over an earlier release")
  Done 2026-12-15: `adb install -r` updated 0.1.0+1 to +2, then to +3. firstInstallTime stayed at 2026-12-14 22:40:39, so each was an update, not a fresh install. After +2 the owner was still signed in. The owner granted Health Connect on +2, and READ_EXERCISE and READ_HEART_RATE were still granted after +3.

## Workflow follow-up

- Add a release-engineering section to PR #14's description with the decisions, the check results and the owner actions.
- Propose the runtime Firebase connection as its own issue and change. Public releases wait for it.
- Before Android developer verification reaches the Philippines in 2027, register as a developer and register `dev.diskard.pawisdom` with the release key.
- Archive this change once the owner checks in groups 5–6 pass, so `release-distribution` and `model-assistance` are synced into `openspec/specs/`.
