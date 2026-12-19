# Design

## Context

`_LiveNoteState.finish()` in `lib/live_note.dart` runs straight from the **Finish** `FilledButton`. It is enabled when the note is ready and non-empty. It writes the finished session and deletes the draft in one batch, then clears the editor right away and shows "Workout finished". Because it clears the note at once, the button disables itself after one call. Both integration tests that finish a workout tap **Finish** and expect the session to be saved.

`RestTimer`, `JournalHome` and the updater already observe the app lifecycle with `WidgetsBindingObserver`, so lifecycle handling here follows an existing pattern.

## Goals / Non-Goals

**Goals:**
- Put a cancellable step in front of `finish()`. Leave `finish()` and what it saves unchanged.
- Make every outcome other than an explicit **Finish workout** a no-op on workout state.

**Non-Goals:**
- A per-exercise finish action. The owner chose the workout-level safeguard.
- A user setting for the countdown length. The duration is a constructor parameter, so it can become a setting later.
- Undo after finishing.

## Decisions

1. **Confirm before committing, using a modal dialog.**
   - A `FinishConfirmation` widget is shown with `showDialog<bool>`. It resolves to `true` only from **Finish workout**. `null` or `false` from Back, a tap outside, expiry or the lifecycle all mean "continue".
   - Alternative: finish at once and offer Undo in the snackbar. Rejected. The issue asks for nothing to be committed before confirmation. Undoing would also mean reversing a batch that has already deleted the draft, possibly while offline.

2. **The dialog owns its countdown.**
   - A one-second `Timer.periodic` counts down from `duration`, 5 seconds by default. It shows the remaining seconds ("Continuing workout in 4 s") and a `LinearProgressIndicator`, and pops `false` at zero.
   - The timer is cancelled in `dispose`, so closing the dialog any other way leaves nothing running.

3. **Cancel when the app is hidden.**
   - The dialog observes the lifecycle and pops `false` on `hidden` or `paused`.
   - It does not react to `inactive`. That state also fires for transient overlays, such as a system dialog or the notification shade on some devices. Closing on it would cancel while the user is still in the app.

4. **One dialog, one finish.**
   - `_LiveNoteState` keeps a `confirming` flag. While it is set, the **Finish** button is disabled and `confirmFinish()` returns early, so taps in the same frame cannot open a second dialog.
   - The dialog sets a `closed` flag on its first pop and ignores any later button press or timer tick.
   - After `true`, `finish()` runs only if the state is still mounted and the note is still non-empty.

5. **Make the safe action prominent.**
   - **Continue workout** is the `FilledButton` with `autofocus`. **Finish workout** is a `TextButton` placed apart from it, so a second tap where **Finish** was does not land on it.

## Risks / Trade-offs

- [Someone who means to finish waits too long] → expiry only continues the workout. Tapping **Finish** again reopens the dialog.
- [Integration tests break on the extra step] → update `workout_flow_test.dart` and `health_test.dart` to tap **Finish workout** after **Finish**.
- [Background detection differs between devices] → covered by widget tests that drive `hidden` and `paused`, plus one manual check on the owner's phone.
