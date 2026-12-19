# Spec Delta

## ADDED Requirements

### Requirement: Confirmed workout finish

Finish SHALL finish a workout only after the user explicitly confirms within a visible countdown, 5 seconds by default. Continue workout SHALL be the default action. Any outcome other than explicit confirmation SHALL keep the workout, with its note, routine, rest timer and pending interpretations, unchanged.

#### Scenario: Confirm within the countdown

- **WHEN** the user taps Finish and then taps Finish workout before the countdown ends
- **THEN** the workout is saved as a finished session once
- **AND** the editor starts a new, empty workout

#### Scenario: Countdown expires

- **WHEN** the user taps Finish and does nothing until the countdown ends
- **THEN** the confirmation closes
- **AND** the workout is not finished
- **AND** the note text, routine, active exercise and rest timer are unchanged

#### Scenario: Continue workout

- **WHEN** the user taps Finish and then taps Continue workout
- **THEN** the confirmation closes and the workout is not finished

#### Scenario: Dismiss or go back

- **WHEN** the user taps outside the confirmation or presses Back while it is open
- **THEN** the confirmation closes and the workout is not finished

#### Scenario: Leave the app

- **WHEN** the app is sent to the background while the confirmation is open
- **THEN** the confirmation is cancelled
- **AND** after returning to the app the workout is not finished and its state is unchanged

#### Scenario: Rapid repeated taps

- **WHEN** the user taps Finish several times in quick succession, or taps Finish workout more than once
- **THEN** at most one confirmation is shown
- **AND** at most one finished session is saved

#### Scenario: Manual activity

- **WHEN** the note holds only a standalone activity such as `pickleball 75 min` and the user taps Finish
- **THEN** the same confirmation is required before the activity is saved
