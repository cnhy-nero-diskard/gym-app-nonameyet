# workout-notes Specification

## Purpose

Let the user train from a freeform note and record what they did and how they felt with minimal interaction between sets.

## Requirements

### Requirement: Freeform workout session

The app SHALL let the user start or resume a workout note and finish it from the same editor. The user SHALL be able to log an exercise and its completed sets in one line, with or without a routine attached.

#### Scenario: Log an exercise after all sets

- **WHEN** the user finishes a plated seated row and writes its name, weights, and reps in a blank workout note
- **THEN** the line is retained in the note as the record of the exercise
- **AND** the user can continue typing or finish the session from the editor

### Requirement: Draft and session persistence

The app SHALL save draft and finished notes to the user's account and retain edits made offline on the device for synchronization when connectivity returns. Annotation status SHALL be independent of saving a note.

#### Scenario: Finish a workout with poor connectivity

- **WHEN** a signed-in user loses connectivity after opening a workout and finishes it while interpretation is pending
- **THEN** the note remains available after reopening the app
- **AND** the saved note syncs after connectivity returns
- **AND** the pending interpretation is visible and can complete independently

### Requirement: Configurable rest timer

The app SHALL provide a rest timer in the workout note with a user-configurable duration. A rest action SHALL start the countdown on the device and surface the next set target when one exists. The timer SHALL resume its displayed state from its deadline after the app is backgrounded.

#### Scenario: Rest between sets

- **WHEN** the user taps Rest after a set
- **THEN** the countdown starts immediately and the next planned target is visible when available
- **AND** the completed weight and reps remain open until the user records them in the note

#### Scenario: Return after the timer expires

- **WHEN** the phone is locked during rest and the deadline passes
- **THEN** the app restores the completed timer state on return
- **AND** the user receives the local completion alert when the device allows it

### Requirement: Training and recovery context

The app SHALL accept optional effort, before- and after-exercise heart rate as a zone label or BPM, and free-text notes before or after a workout. The user SHALL be able to attach a later soreness or recovery note to the original session.

#### Scenario: Record a quick exercise observation

- **WHEN** the user enters an effort label and the before and after heart-rate readings for an exercise
- **THEN** the app shows the effort and preserves the reported readings with their timing and representation

#### Scenario: Record next-day soreness

- **WHEN** the user attaches a soreness note to yesterday's workout
- **THEN** the app displays it with its own date and the linked workout

### Requirement: Manual cardio and sport activity

The app SHALL accept manually logged cardio and sport activity in a freeform note, including activities in a lifting session and standalone activities.

#### Scenario: Log a warm-up and a sport session

- **WHEN** the user logs a `20 min elliptical warm-up` in a workout and `pickleball 75 min` on another day
- **THEN** the app retains the elliptical entry with the workout and shows pickleball as a standalone activity
- **AND** both entries display their reported duration
