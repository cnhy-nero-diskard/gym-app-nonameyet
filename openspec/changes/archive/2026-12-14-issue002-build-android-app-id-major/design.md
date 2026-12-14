# Design

## Context

The ID appears in two settings in `android/app/build.gradle.kts` (`namespace` and `applicationId`) and in the `package` line of four Kotlin sources under `android/app/src/main/kotlin/dev/fitnessjournal/fitness_journal/`. `AndroidManifest.xml` names its activities and the Health Connect `activity-alias` relative to the namespace (`.MainActivity`, `.HealthPrivacyActivity`, `.HealthPermissionUsage`), so it follows the namespace with no edits. The `debug` and `profile` source sets contain only manifests and no package references. The app has only run against local emulators, so no real user data lives in any installed build.

## Goals / Non-Goals

**Goals:**
- One consistent identity: application ID, namespace and Kotlin package all become `dev.diskard.pawisdom`.

**Non-Goals:**
- Migrating data or permissions from builds installed under the old ID.
- Renaming the Dart package or the platform channel names.

## Decisions

- **Change the namespace and Kotlin package along with the application ID.** Changing only `applicationId` would build and install, but it would leave the code under a package name that no longer matches anything. Moving all three keeps the relative manifest names and the R and BuildConfig classes in one package. Alternative considered: change `applicationId` only. It's a smaller diff, but it leaves a lasting mismatch for every later reader.
- **Keep the channel names `fitness_journal/rest` and `fitness_journal/health`.** They are strings shared between Dart and Kotlin, not tied to the application ID. Renaming them would touch Dart code for no behavioural gain, and the Dart package rename is still an open owner decision under issue #2.
- **Move the files with `git mv`.** This keeps file history and makes the diff a pure rename plus four one-line `package` edits.
- **No in-app migration.** Old builds held only emulator data, so the cost of a clean reinstall is re-granting Health Connect permissions. Health Connect's own records are not lost.

## Risks / Trade-offs

- [A stale build output still holds classes from the old package] → Run `flutter clean` before the first build after the move.
- [An old build stays installed next to the new one and causes confusion] → The migration plan uninstalls it first. The two builds show the same label until the app is renamed.
- [Health Connect privacy entry breaks if the alias stops resolving] → The spec scenario "Permissions rationale opens" is checked on a device.

## Migration Plan

1. Uninstall the old build: `adb uninstall dev.fitnessjournal.fitness_journal`.
2. `flutter clean`, then build and install the new one.
3. Grant Health Connect permissions again when the app asks.

Rollback: revert the commit and reinstall the old build. The new build would then have to be uninstalled in the same way.
