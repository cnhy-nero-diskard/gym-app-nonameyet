# fitness-history Specification

## Purpose

Give the user a shared history for workouts, sport, body weight, and recovery, with meaningful lifting comparisons for each setup.

## Requirements

### Requirement: Fitness timeline and record detail

The app SHALL offer a fitness timeline from the main screen. It SHALL show completed workout notes, standalone activities, imported workouts, weigh-ins, and recovery notes with their dates and sources when known. A workout detail SHALL retain its original note when available and its recorded context.

#### Scenario: Review a mixed week of activity

- **WHEN** a week includes a completed lifting note, an imported pickleball session, an Arboleaf weigh-in, and a recovery note
- **THEN** the user can find each entry in the timeline and identify its source
- **AND** opening the linked lifting session shows the original note and the recovery observation

#### Scenario: Review an undated workout

- **WHEN** the user approves a historical session with no confirmed date
- **THEN** it remains accessible with an undated label and its source order

### Requirement: Comparable lifting progress

The app SHALL show completed loads, reps, and available effort across comparable sessions for an exercise. Progress comparisons SHALL use a compatible station and setup with known units and explicit or resolved values. The app SHALL show which recorded results support the comparison.

#### Scenario: Show a rep improvement on the same setup

- **WHEN** two dated sessions on the same cable tower and attachment show different rep counts at the same weight
- **THEN** progress shows both results and the rep change at that weight
- **AND** a session from a different or unresolved tower remains visible in its own workout detail

### Requirement: Body-weight history

The app SHALL show a body-weight trend from dated weigh-ins and let the user inspect the measurement and its original unit.

#### Scenario: View weigh-ins with mixed units

- **WHEN** the body-weight timeline contains confirmed measurements in kg and lb
- **THEN** the trend uses a consistent display unit
- **AND** each reading retains its original reported value and unit in detail

### Requirement: Private account history

The app SHALL keep fitness records and their source notes private to the account that owns them.

#### Scenario: Open history from another account

- **WHEN** another account signs in on the same device
- **THEN** the history shows only the signed-in account's records, including when the device is offline
