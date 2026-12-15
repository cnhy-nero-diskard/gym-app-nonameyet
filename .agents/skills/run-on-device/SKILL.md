---
name: run-on-device
description: Build, install, and launch Pawisdom in debug mode on a selected Android emulator or phone. Use when asked to run the app on a device from the current checkout or a named Git worktree.
---

# Run on device

1. Use the current checkout unless a worktree was named. Resolve it with `git worktree list` and confirm its branch and `pubspec.yaml`. Run all build commands there; don't switch the original checkout. Read the device and Firebase sections of that checkout's `README.md`.
2. Use `flutter devices` to find the requested Android target. Prefer an Android emulator when no device is specified; ask if the choice is ambiguous or only a phone is available. Start the requested AVD if needed. If a requested wireless phone is missing, use `adb-wireless`. Use the selected ID with `flutter run -d` and the verified serial with `adb -s`; never install on all devices.
3. Use the local Firebase emulators by default. Start them from the selected checkout with `firebase emulators:start --project demo-fitness-journal --only auth,firestore` and wait for readiness. Reuse a running instance only if it's the intended demo project with the intended rules; don't stop an unrelated process occupying the ports.

   For an Android virtual device, run:

   ```sh
   flutter run -d "$device" --debug --no-resident --dart-define=USE_FIREBASE_EMULATORS=true
   ```

   For a phone using local Firebase, route both emulator ports over the selected ADB connection and override the host:

   ```sh
   adb -s "$serial" reverse tcp:9099 tcp:9099
   adb -s "$serial" reverse tcp:8080 tcp:8080
   flutter run -d "$device" --debug --no-resident --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=EMULATOR_HOST=127.0.0.1
   ```

   Only when live Firebase is requested, use `flutter run -d "$device" --debug --no-resident --dart-define-from-file=firebase-client.local.json` from the selected checkout. If the file is missing, stop and point to the README setup; don't copy configuration from another worktree or print its contents. Keep App Check debug tokens private.
4. Wait for Flutter to finish building, installing, and launching before reporting success. If signers conflict with an existing install, stop and report it; never uninstall or clear app data without permission. Report the checkout, branch, device, Firebase mode, and launch result. Leave Firebase emulators serving a successful local run and tell the user how to stop them.
