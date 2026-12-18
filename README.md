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

## Use your own Firebase project

Pawisdom brings its own infrastructure: everyone runs it on their own Firebase project, with their own keys and billing. There is no shared backend. The owner's project, `pawisdom` (Firestore in `asia-southeast1`), is owner-only: once an owner's account exists, sign-ups are turned off.

### Prepare a project

1. Create a Firebase project. Enable email/password authentication, and create a Firestore database.
2. Register an Android app with the package `dev.diskard.pawisdom`, and add the release certificate's SHA-256 to it ([docs/release.md](docs/release.md#register-the-release-certificate)).
3. Deploy the included rules with `firebase deploy --only firestore:rules --project <your-project>`.
4. Enable Firebase AI Logic and App Check if you want the Gemini fallback ([docs/release.md](docs/release.md#app-check-with-play-integrity-sideloaded-apks)).

### Connect the app

A build without compiled Firebase configuration opens **Connect Firebase** on first launch. On a device that holds a personal build's data, it shows a migration gate instead and connects nothing over that data. Either path validates the same four values: the project ID, the project number, the Android app ID and its API key. It then shows the project's identity for you to confirm.

- **Find my projects with Google** asks Google for read-only access (`firebase.readonly`) to the Firebase projects your account can open, only when you tap it. Choose your project, and Pawisdom reads that project's Android app configuration through the Firebase Management API. It keeps no Google token and requests no offline access. Google may remember that you allowed access: remove Pawisdom under **Third-party apps & services** at [myaccount.google.com/permissions](https://myaccount.google.com/permissions) to revoke it. This path needs the publisher's OAuth client ([docs/release.md](docs/release.md#publisher-oauth-client)).
- **Choose google-services.json** reads a file you download from the Firebase console under Project settings → Your apps → `dev.diskard.pawisdom`. It needs no Google access, and the file never leaves the device. A file with several apps is fine: Pawisdom picks the one for `dev.diskard.pawisdom` and refuses a file with none, or with more than one.

After you confirm, Pawisdom saves only those four values, in private storage that Android excludes from backup. Journal sign-in stays separate: sign in or create an account with your email and password for that project. Later launches reuse the saved project without asking Google again.

### Develop against your project

For development, a personal build can still compile the configuration in. Write the Android app's client configuration to `firebase-client.local.json`. Git ignores it, so don't commit it. The file holds `FIREBASE_PROJECT_ID`, `FIREBASE_APP_ID`, `FIREBASE_API_KEY` and `FIREBASE_SENDER_ID`. The values come from `firebase apps:sdkconfig ANDROID <app-id> --project <your-project>`: the project ID, the `mobilesdk_app_id`, the `current_key` and the project number.

A build with compiled configuration is a transition build. On a device without a saved connection it offers to move to the compiled project: it saves the project on the device, then runs like any connected build. It never imports the compiled values again, even after you disconnect. This is how a device moves from a personal build to public releases ([docs/release.md](docs/release.md#move-a-personal-installation)).

```sh
flutter run --dart-define-from-file=firebase-client.local.json
```

[docs/release.md](docs/release.md) covers the rest:
- your release key
- release builds and their checks
- App Check with Play Integrity
- turning off sign-ups once your own account exists

## Check account isolation

```sh
firebase emulators:exec --project demo-fitness-journal --only auth,firestore 'node tool/check_owner_rules.mjs'
```

The check creates two disposable emulator accounts, reopens their saved notes after signing in again, and checks the rules in both directions.

## Model-assisted review

The app asks AI models to classify the phrases in a note line's comment, to propose one of your known exercises for a line with no name, and to pick a substitute when a station is busy. Local code still parses every name, weight, rep, unit and set count, and splits comments into verbatim phrases. A model only chooses among options the app supplies. Each annotation and accepted swap records the model that answered, and the preview shows it as `via <model>`. A line with no comment and a known exercise name completes without a request, even offline.

**Models.** Jev by TypeSafe AI, pinned to `jev-1.14.0`, answers first. Jev answers typed questions (yes/no and multiple choice) with probabilities, in about 100 ms, for $0.042 per million input tokens. That fits choosing among supplied options, and it cannot invent a phrase or an exercise the way free-text answers can. The version is pinned because the `jev-latest` alias would change answers silently. Gemini 3.1 Flash-Lite (`gemini-3.1-flash-lite`), through Firebase AI Logic and the Gemini Developer API, answers the same questions when:

- the account has no Jev key
- Jev is unreachable, rate-limited or failing after its retries
- Jev returns an answer that doesn't match the questions

When neither model answers, the line offers **Retry interpretation** and keeps its parsed values. The app calls both models directly from the phone. There is no hosted model service.

**Jev key.** Each account pastes its own TypeSafe API key in **AI settings**, the sparkle icon in the app bar. The app checks the key with Jev and saves it only in that account's `users/{uid}/settings/ai` document. It shows only the last four characters. You can replace or remove the key there.

No key is compiled into any build, committed or given to CI. The release check (`tool/check_apk.sh`) fails any APK that contains your local Jev key. A future public release will carry no Firebase config or keys. It gets only the signing key, and it uses Gemini until the user saves a key. The git-ignored `typesafe.local.json` holds a key for the developer benchmark only. The app never reads it.

**Run with Firebase.** With `firebase-client.local.json` in place, run:

```sh
flutter run --dart-define-from-file=firebase-client.local.json
```

Firebase AI Logic requires App Check:

- **Debug builds** use the App Check debug provider. On first launch the SDK logs a debug token. Register it in the Firebase console under App Check → Apps → Manage debug tokens. To keep one registered token across reinstalls, pass it with `--dart-define=APP_CHECK_DEBUG_TOKEN=<token>` on debug runs. Keep it out of the file you build releases with, and delete tokens you no longer use.
- **Release builds** use Play Integrity and never carry a debug token. A sideloaded release needs the release certificate registered, App Check set to accept apps from outside Google Play, and the Play Integrity API enabled ([docs/release.md](docs/release.md#app-check-with-play-integrity-sideloaded-apks)). Do it before 2027-01-21, when Firebase permanently enforces App Check for AI Logic. Until then the Gemini fallback may be rejected in a release build, but Jev still answers.
- **Emulator mode** skips App Check and the Gemini fallback, so only Jev answers.

**Terms and monitoring.** Leave Firebase AI Logic monitoring off in the console. The app never turns it on. On `pawisdom`, the fallback runs on the Spark plan under the Gemini API's unpaid-service terms, which allow prompts to be used for product improvement and human review. The owner accepts this as the project's only user.

**Owner-only project.** `pawisdom` is owner-only, and sign-ups are turned off once the owner's account exists. Anyone else connects the app to their own Firebase project at runtime ([Connect the app](#connect-the-app)), or builds from source with their own config and signing key. Their notes, Gemini quota and terms are then their own. Personal builds carry their project's client config, so they are installed only on their owner's devices and never published ([docs/release.md](docs/release.md#distribution)).

**What leaves the device.** A request carries only:

- the note line being decided, or the planned exercise and its movement
- the line's comment phrases
- the options to choose from, with each question's instructions

It never carries your account ID, email, other notes, history or saved rules. The Jev key is sent only to Jev, in the `Authorization` header.

**Legacy backend.** `backend/` is the earlier Node service. It called Ollama at `OLLAMA_URL`, and the app reached it through the `MODEL_ENDPOINT` Dart define. The app no longer uses either. The service stays only because CI's required **Backend** check runs its tests, and a follow-up will remove it.

**Benchmark.** To measure the three representative notes against Jev, save `{"TYPESAFE_API_KEY": "…"}` as `typesafe.local.json` in the repository root and run `dart run tool/decision_benchmark.dart`. It prints each note's latency, accepted context, answering model and input tokens. On 2026-12-14, from the development Mac, Jev (`jev-1.14.0`) answered all three representative notes:

| Note | Latency | Input tokens | Classification |
|---|---|---|---|
| `Plated seated row 26.3x28.8x31.3kg 12x12x10rps (easy)` | 0.32 s | 450 | effort · easy |
| `Bench press 10kg 12x12rps (nowhere close to 1 rep with 20kg)` | 0.26 s | 467 | none; the phrase stays in the comment |
| `Cable lateral raise 5kg 10rps (painful but no lingering aches)` | 0.26 s | 592 | during · painful, after · no lingering aches |

The three requests used 1,509 input tokens, an estimated $0.000063 at $0.042 per million input tokens. Output tokens are free. All three exercise names, weights, reps and set counts came from parsing on the device; Jev only classified the comment phrases. The earlier Ollama backend put "no lingering aches" in the during-exercise observation; Jev now places it after the exercise.

## Device checks

**Android integration** runs daily at 18:17 UTC (02:17 Manila the next day). To run it on demand, choose Actions → Android integration → Run workflow, select the branch and confirm. Emulator startup and device tests run separately to keep pull requests fast. Check the run before merging risky device changes and link failures in follow-up issues.

Start an Android virtual device and run this from the repository root. The tests inject a fake model decider, so the suite needs no key or live model. It uses disposable Firebase accounts.

```sh
firebase emulators:exec --project demo-fitness-journal --only auth,firestore 'bash tool/test_device.sh'
```

The Health Connect fixture check also accepts `HEALTH_FIXTURE_ORIGIN` as a Dart define. On a dedicated device, supply the origin of a synthetic one-hour session and grant exercise read permission. With `CHECK_HEART=true`, grant optional heart-rate access and provide one associated 118 BPM sample. The unavailable-device check uses `EXPECT_UNAVAILABLE=true`.

## Check for updates

Public Android builds check GitHub for stable releases at launch, at most once every 24 hours. You can use **Settings → Check for updates** from setup, sign-in or the journal at any time. The check sends no Firebase credentials or workout data. Personal and debug builds skip it.

Review the notes and choose **Later** to wait for the next eligible launch or **Skip this version** to wait for a higher build. A manual check can still find a skipped version. Prompts wait while you log a workout. Downloads require your approval, and Android asks separately before installing.

## Build a release

Release builds are signed with a dedicated release key and checked before anyone installs them. A release build without the key fails. It never falls back to the debug key.

```sh
export PAWISDOM_KEY_PROPERTIES="$HOME/.config/pawisdom/release/key.properties"
tool/build_release.sh personal --build-number <a code above android/personal-high-water-mark>
```

Create the key once with `tool/create_release_key.sh`. A personal build carries your Firebase config, so install it only on your own devices. [docs/release.md](docs/release.md) covers:
- the key, its backups and recovery
- the release check
- version codes and the personal high-water mark
- installing a build
- moving a personal installation to public releases
- App Check for sideloaded APKs
- distribution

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

**Backend** tests the legacy `backend/`, which the app no longer uses. It starts a temporary loopback server and checks for a 404 on an unknown route and a 401 on an unauthenticated interpretation request. No model or Firebase credentials are needed.

```sh
cd backend
npm ci
npm test
```

## Contribute a change

Start from updated main and create a short-lived branch with `git switch -c <change-name>`. Push with `git push -u origin <change-name>` and open a ready-for-review pull request into main. Link the issue, summarize the changes and report tests and gaps.

Autoship creates the branch from clean, current main or reuses your existing change branch. It pushes checkpoints and opens or reuses the PR. If handoff fails, retry the PR lookup for the same branch and base. Use `--no-push` for local commits or `--dry-run` to skip commits too. Neither mode writes to GitHub.

Merge manually when the branch is up to date with main and **Flutter**, **Firestore rules** and **Backend** all pass. No reviewer approval is required. Dependabot PRs follow the same checks.
