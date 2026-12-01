# Workout journal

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

Register the Android package `dev.fitnessjournal.fitness_journal`, enable email/password authentication, and create a Firestore database. Deploy the included rules with `firebase deploy --only firestore:rules --project YOUR_PROJECT_ID`. Supply the Android app's Firebase client configuration with `--dart-define-from-file` using a local JSON file containing `FIREBASE_PROJECT_ID`, `FIREBASE_APP_ID`, `FIREBASE_API_KEY`, and `FIREBASE_SENDER_ID`.

## Check account isolation

```sh
firebase emulators:exec --project demo-fitness-journal --only auth,firestore 'node tool/check_owner_rules.mjs'
```

The check creates two disposable emulator accounts, reopens their saved notes after signing in again, and checks the rules in both directions.
