# Pawisdom

Pawisdom is a personal fitness journal for logging workouts in freeform notes, reviewing sets and tracking progress.

## Run on an Android emulator

Install Flutter and the Android SDK, then start an Android virtual device. With the Firebase CLI and a JDK installed, run the local services from the project root.

```sh
firebase emulators:start --project demo-fitness-journal --only auth,firestore
```

In a second terminal, start the app and choose **Create an account**.

```sh
flutter run --dart-define=USE_FIREBASE_EMULATORS=true
```

The Android emulator reaches the host at `10.0.2.2`. Set `EMULATOR_HOST` with another Dart define if you use an ADB reverse tunnel.

## Use a Firebase project

The app's Firebase project is `pawisdom`, with Firestore in `asia-southeast1` and the Android app registered as `dev.diskard.pawisdom`. For a different project, register that Android package, enable email/password authentication, and create a Firestore database. Deploy the included rules with `firebase deploy --only firestore:rules --project pawisdom` (or your project ID).

Supply the Android app's Firebase client configuration in a local JSON file named `firebase-client.local.json`. Git ignores it, so don't commit it. The file holds `FIREBASE_PROJECT_ID`, `FIREBASE_APP_ID`, `FIREBASE_API_KEY` and `FIREBASE_SENDER_ID`. The values come from `firebase apps:sdkconfig ANDROID <app-id> --project pawisdom`: the project ID, the `mobilesdk_app_id`, the `current_key` and the project number.

```sh
flutter run --dart-define-from-file=firebase-client.local.json
```

## Check account isolation

```sh
firebase emulators:exec --project demo-fitness-journal --only auth,firestore 'node tool/check_owner_rules.mjs'
```

The check creates two disposable emulator accounts, reopens their saved notes after signing in again, and checks the rules in both directions.

## Model-assisted review

Run the Node backend behind HTTPS with a Firebase project ID in `GCLOUD_PROJECT` and an Ollama server reachable at `OLLAMA_URL` (default `http://127.0.0.1:11434`). Set `MODEL_ENDPOINT` as a Dart define for the Android client. The service verifies the signed-in user's Firebase ID token before sending the note and its context to the model.

For local development, run `ollama pull qwen2.5:1.5b`, start Ollama, then run the following with the Firebase emulators running.

```sh
cd backend
npm ci
GCLOUD_PROJECT=demo-fitness-journal FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 npm start
```

The debug emulator client uses host port 8787. Run `node backend/benchmark.mjs` from the repository root to measure the three synthetic example notes.

On the development Mac, the first representative note took 2.00 s and the next two took 0.49 s and 0.44 s. All three exercise names matched after case normalization. One of three contextual reviews needed a correction. The model placed “no lingering aches” in the during-exercise observation. The source note and local numeric sets stayed available. This run used 310 input and 129 output tokens with a local model and incurred $0 in provider usage charges.

## Device checks

**Android integration** runs daily at 18:17 UTC (02:17 Manila the next day). To run it on demand, choose Actions → Android integration → Run workflow, select the branch and confirm. Emulator startup and device tests run separately to keep pull requests fast. Check the run before merging risky device changes and link failures in follow-up issues.

Start an Android virtual device and run this from the repository root. The script starts a loopback fixture on port 8787 for the offline review test, so stop any local model backend first. It uses disposable Firebase accounts and requires no live model.

```sh
firebase emulators:exec --project demo-fitness-journal --only auth,firestore 'bash tool/test_device.sh'
```

The Health Connect fixture check also accepts `HEALTH_FIXTURE_ORIGIN` as a Dart define. On a dedicated device, supply the origin of a synthetic one-hour session and grant exercise read permission. With `CHECK_HEART=true`, grant optional heart-rate access and provide one associated 118 BPM sample. The unavailable-device check uses `EXPECT_UNAVAILABLE=true`.

## App icon

The launcher icon is the Pawisdom "nib drop": a cream drop on green `#285C49`. Its artwork lives in `assets/icon/`: the SVG sources, the 1024 px layers the Android icons are generated from, and `pawisdom_icon_512.png` for the Play Store listing. The generator is `flutter_launcher_icons`, configured in `pubspec.yaml`. After changing the artwork, regenerate the adaptive, themed (monochrome) and legacy Android icons from the repository root:

```sh
dart run flutter_launcher_icons
```

Reinstall the app to see the new icon. Some launchers keep showing the old one until they restart.

## Run the required checks

CI runs on every pull request into main and every push to main. Start from a clean checkout with Flutter 3.50.1 stable, the Android SDK, JDK 21 and Node 22.

**Flutter** runs from the repository root.

```sh
flutter pub get
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
flutter build apk --debug
```

**Firestore rules** uses `npm install --global firebase-tools@15.34.2` and the command in [Check account isolation](#check-account-isolation).

**Backend** starts a temporary loopback server and checks for a 404 on an unknown route and a 401 on an unauthenticated interpretation request. No model or Firebase credentials are needed.

```sh
cd backend
npm ci
npm test
```

## Contribute a change

Start from updated main and create a short-lived branch with `git switch -c <change-name>`. Push with `git push -u origin <change-name>` and open a ready-for-review pull request into main. Link the issue, summarize the changes and report tests and gaps.

Autoship creates the branch from clean, current main or reuses your existing change branch. It pushes checkpoints and opens or reuses the PR. If handoff fails, retry the PR lookup for the same branch and base. Use `--no-push` for local commits or `--dry-run` to skip commits too. Neither mode writes to GitHub.

Merge manually when the branch is up to date with main and **Flutter**, **Firestore rules** and **Backend** all pass. No reviewer approval is required. Dependabot PRs follow the same checks.
