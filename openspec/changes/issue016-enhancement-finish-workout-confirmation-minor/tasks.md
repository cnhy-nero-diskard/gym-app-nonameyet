# Tasks

## 1. Confirmation dialog

- [x] 1.1 Add a `FinishConfirmation` dialog widget.
  - It takes a `duration`, 5 seconds by default, and returns `true` only from **Finish workout**.
  - It has a one-second countdown with visible seconds and a progress bar, and pops `false` when the countdown ends.
  - It pops `false` on the `hidden` or `paused` lifecycle states, but not on `inactive`.
  - It has a `closed` guard and cancels its timer in `dispose`.
  - **Continue workout** is the autofocused `FilledButton`.
  - Verify with new widget tests in `test/finish_confirmation_test.dart`, driven by `tester.pump(duration)` and `handleAppLifecycleStateChanged`. They must cover: confirm before expiry, expiry, Continue workout, a tap outside, Back, `hidden` and `paused` (each cancels), `inactive` (does not cancel), and a double tap on Finish workout (resolves once).

## 2. Wire it into the workout note

- [x] 2.1 In `lib/live_note.dart`, route the **Finish** button through `confirmFinish()`.
  - `confirmFinish()` sets a `confirming` flag, disables **Finish** while the dialog is open, and calls the unchanged `finish()` only on `true`, and only while the state is still mounted and the note is non-empty.
  - Verify with a new `integration_test/finish_confirmation_test.dart` against the Firebase emulators, set up like `workout_flow_test.dart`. `LiveNote` has no unit-test fake store. Expiry, Back and backgrounding must leave the note text, routine items, active exercise and draft unchanged, with no session saved. Confirming must save exactly one session, including after rapid taps on **Finish**. A standalone `pickleball 75 min` note must also need confirmation.
- [x] 2.2 Update `integration_test/workout_flow_test.dart` and `integration_test/health_test.dart` to tap **Finish workout** after **Finish**. Verify that both pass on the emulator, set up as in the device-test setup.

## 3. Integration check

- [x] 3.1 Run `flutter analyze` and `flutter test` and verify both are clean. On the owner's phone, verify these against a release build:
  - expiry continues the workout;
  - switching apps during the countdown cancels it;
  - pulling down the notification shade does not cancel it;
  - confirming saves the workout once, and it shows in History.

## Workflow follow-up

- Archive the change after review, and sync the `workout-notes` delta.
- Comment on #16 that item 7 is done as a workout-level confirmation, with the reason.
