# Proposal

## Why

One tap on **Finish** in the workout note saves the session, clears the editor and starts a new one. Nothing asks first. A mistaken tap mid-workout ends the session early and splits the workout in two. [#16](https://github.com/cnhy-nero-diskard/pawisdom/issues/16) item 7 asks for a confirmation step with a countdown. It was written as if there were a "Finish Exercise" control. Pawisdom has none: an exercise counts as done once its note line is written. So the safeguard goes on the only finish action there is, which finishes the whole workout.

## What Changes

- Tapping **Finish** opens a confirmation dialog instead of finishing at once. The dialog shows a visible countdown, 5 seconds by default.
- The dialog has two actions. **Continue workout** is the safe default. **Finish workout** is the only way to finish.
- The dialog closes and the workout continues when the countdown expires. Tapping outside the dialog, pressing Back or sending the app to the background also closes it. None of these finishes the workout, and the note, routine, rest timer and pending interpretations stay as they were.
- A burst of taps opens at most one dialog and finishes the workout at most once.
- What finishing saves, and how it saves offline, is unchanged. Manual activities such as `pickleball 75 min` go through the same confirmation, because they use the same button.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `workout-notes`: adds a requirement that finishing a workout needs an explicit confirmation within a countdown, and that every other outcome continues the workout.

## Impact

- Code: `lib/live_note.dart`, where the **Finish** button and `finish()` live, plus a small dialog widget.
- Tests: new widget tests for the dialog. `integration_test/workout_flow_test.dart` and `integration_test/health_test.dart` tap **Finish** and must also confirm.
- No data model, Firestore, dependency or release changes.

Source: [#16](https://github.com/cnhy-nero-diskard/pawisdom/issues/16), item 7. The owner chose to apply the safeguard to the workout **Finish** action rather than add a per-exercise finish. No prerequisite changes.
