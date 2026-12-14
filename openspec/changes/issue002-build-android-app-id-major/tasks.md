# Tasks

## 1. Rename the application ID

- [x] 1.1 Set `namespace` and `applicationId` to `dev.diskard.pawisdom` in `android/app/build.gradle.kts`, and verify both lines with `grep -n "dev.diskard.pawisdom" android/app/build.gradle.kts`
- [x] 1.2 Use `git mv` to move `ConnectedHealth.kt`, `HealthPrivacyActivity.kt`, `MainActivity.kt` and `RestTimer.kt` from `android/app/src/main/kotlin/dev/fitnessjournal/fitness_journal/` to `android/app/src/main/kotlin/dev/diskard/pawisdom/`, remove the empty old folders, and verify `git status` shows four renames
- [x] 1.3 Change each moved file's first line to `package dev.diskard.pawisdom`, and verify that `git grep -n "fitnessjournal"` finds nothing outside `openspec/changes/archive/` (the README is handled in 1.4)
- [x] 1.4 Update the Firebase setup section in `README.md` to name the package `dev.diskard.pawisdom` and the project `pawisdom`, and verify `git grep -n "dev.fitnessjournal"` returns no matches outside `openspec/`
- [x] 1.5 Run `flutter clean`, then `flutter test` and `flutter build apk --debug`, and verify both succeed and `aapt2 dump packagename build/app/outputs/flutter-apk/app-debug.apk` (or `apkanalyzer manifest application-id`) prints `dev.diskard.pawisdom`

## 2. Device verification

- [ ] 2.1 Uninstall the old build with `adb uninstall dev.fitnessjournal.fitness_journal`, install the new debug build, and verify that `adb shell pm list packages | grep -E "pawisdom|fitnessjournal"` lists only `package:dev.diskard.pawisdom`
- [ ] 2.2 Grant Health Connect access from the app, then open the app's privacy information from Health Connect's permission screen, and verify the app's health data privacy screen appears
- [ ] 2.3 Sign in against Firebase project `pawisdom` with `flutter run --dart-define-from-file=firebase-client.local.json` (needs email/password sign-in turned on in the console), and verify a workout note saves and reloads

## Workflow follow-up

- Archive the change once the PR is merged, so `app-identity` is synced into `openspec/specs/`.
