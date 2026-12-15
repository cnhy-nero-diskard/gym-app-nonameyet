# Proposal

Source issue: [#2 Meet baseline release requirements](https://github.com/cnhy-nero-diskard/pawisdom/issues/2), scope item 6 ("Release build") and the release-build follow-ups left by the AI decisions change. Prerequisite changes, both archived:
- `2026-12-14-issue002-build-android-app-id-major`: the application ID must be final before the release key is created.
- `2026-12-14-issue002-feature-ai-decisions-minor`: it added App Check, and it deferred the Play Integrity setup for sideloaded builds to this item.

## Why

The `release` build type is still signed with the machine's debug key, so the owner can't install a release build that later APKs and in-app updates can upgrade. The owner's `pawisdom` Firebase project is for the owner alone, yet nothing stops it reaching a published APK or accepting new accounts. The Gemini fallback in a sideloaded release build also stops working once Firebase re-enforces App Check for AI Logic on 2027-01-21, unless Play Integrity is set up for apps outside Google Play.

## What Changes

- Release builds are signed with a dedicated release key read from an uncommitted `key.properties`. When the file, a value in it or the keystore is missing, a release build fails and names the problem. It never falls back to the debug key. Debug builds and CI are unaffected.
- A key tool creates the release keystore and `key.properties` outside git without overwriting existing files, and prints the certificate fingerprints. The release certificate's SHA-256 fingerprint is committed, so every release and future in-app update can be checked against the same signer.
- A release check verifies an APK's signer and package. It scans the APK for Firebase client configuration, the local Jev key and any App Check debug token.
  - **Personal builds:** built with the owner's local Firebase config, named `…-personal.apk`, and installed directly on the owner's devices.
  - **Public builds:** must contain none of those values.
- No public APK is published until the app can connect to a user-supplied Firebase project at runtime. That connection is a separate, follow-up change.
- Release builds never carry an App Check debug token. Docs cover the Play Integrity setup for a sideloaded APK: register the release certificate, use App Check's outside-Google-Play verdict settings, and enable the Play Integrity API.
- The project owner turns off account creation in their own Firebase project, and their existing account keeps signing in. The docs explain how anyone else deploys Pawisdom on their own Firebase project and signing key.
- New `docs/release.md` covers key generation, backup, recovery, building, checking, installing, Firebase isolation, App Check and distribution. The README's Firebase and App Check sections are updated to match.
- Unchanged: the application ID, every debug and CI build, the app's runtime behaviour, and the AI integration. No GitHub Actions release workflow, in-app updater or runtime Firebase connection is built here.

## Capabilities

### New Capabilities
- `release-distribution`: how release APKs are signed, checked and distributed, and how personal builds are kept apart from public ones. It also covers the release signer staying the same across updates, and keeping a personal build's Firebase project owner-only.

### Modified Capabilities
- `model-assistance`: "Fallback requests are attested" gains a sideloaded release-build scenario, and forbids an App Check debug token in release builds.

## Impact

- `android/app/build.gradle.kts`: release signing config and a fail-closed check before release builds. The debug-key fallback is removed.
- New `tool/create_release_key.sh`, `tool/check_apk.sh` and `tool/build_release.sh`, plus a committed `android/release-certificate.sha256` once the owner has created the key.
- `.gitignore`: the root ignores signing files too.
- New `docs/release.md`, and an updated `README.md`.
- Owner actions, each needing explicit approval:
  - creating and backing up the key
  - registering the certificate and Play Integrity for `pawisdom`
  - turning off sign-ups and removing stray accounts
  - possibly a Play Console account for Play Integrity linking and Android developer verification
- Devices: a release build is signed with a different certificate from debug builds. Uninstall the debug build before installing the first release, then grant Health Connect access again. Notes are stored in Firestore and reload after signing in.
- CI: no change. It still builds debug APKs without secrets.
