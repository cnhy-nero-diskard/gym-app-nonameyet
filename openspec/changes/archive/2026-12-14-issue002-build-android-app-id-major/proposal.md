# Proposal

Source issue: [#2 Meet baseline release requirements](https://github.com/cnhy-nero-diskard/gym-app-nonameyet/issues/2) (scope item 2, "Application ID"). Prerequisite changes: none.

## Why

The Android app still ships under the placeholder ID `dev.fitnessjournal.fitness_journal`, but the real Firebase project `pawisdom` registers its Android app as `dev.diskard.pawisdom`. The ID must be settled before the first everyday install, because every later change of ID strands installed data and permissions again.

## What Changes

- **BREAKING**: The Android application ID changes from `dev.fitnessjournal.fitness_journal` to `dev.diskard.pawisdom`. Android treats the result as a different app: it installs alongside any existing build instead of upgrading it, and Health Connect permissions must be granted again.
- The Kotlin namespace and package move to `dev.diskard.pawisdom` so the build, the sources and the manifest's relative component names stay consistent.
- The README's Firebase setup instructions name the new package.
- Unchanged: the Dart package name (`fitness_journal`), the platform channel names (`fitness_journal/rest`, `fitness_journal/health`), the user-visible app name and the icon. Renaming the app and Dart package is a separate decision under issue #2.

## Capabilities

### New Capabilities
- `app-identity`: how the Android app identifies itself to the operating system and to Firebase.

### Modified Capabilities
<!-- None: no existing requirement names or depends on the application ID. -->

## Impact

- `android/app/build.gradle.kts` (`namespace`, `applicationId`).
- `android/app/src/main/kotlin/`: the four Kotlin sources move to `dev/diskard/pawisdom/` and change their `package` lines.
- `README.md` Firebase setup section.
- Devices: the old build should be uninstalled by hand. Local data in it is not carried over, and Health Connect access is granted again on first use.
- Firebase: no change. The Android app `dev.diskard.pawisdom` is already registered in project `pawisdom`.
