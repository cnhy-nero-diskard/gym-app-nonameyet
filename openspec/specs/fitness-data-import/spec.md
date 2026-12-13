# fitness-data-import Specification

## Purpose

Bring Arboleaf weigh-ins and completed watch activities into the user's fitness history with their source and available details.

## Requirements

### Requirement: Reviewed Arboleaf export import

The app SHALL accept an Arboleaf measurement export, either the XLSX workbook the app produces or a CSV, and preview the parsed date or time, body weight, and unit. The user SHALL be able to review duplicate, incomplete, or invalid rows and confirm the valid measurements to save.

#### Scenario: Review a partly valid export

- **WHEN** an export has two valid weigh-ins, a row with a missing unit, and a row with an invalid measurement
- **THEN** the preview shows the valid readings and indicates which rows need a correction
- **AND** confirming the valid readings makes those readings available in body-weight history

#### Scenario: Select an overlapping export again

- **WHEN** a later export includes an earlier imported reading and a new reading
- **THEN** the preview identifies the earlier reading and the new one
- **AND** saving the import adds one copy of the new reading

### Requirement: Enable Health Connect activity import

The app SHALL let the user enable importing completed exercise sessions from Health Connect to their fitness history. It SHALL request permission to read exercises and allow separate permission for optional heart-rate details. The app SHALL report unavailable access and keep manual activity entry available.

#### Scenario: Import from the Huawei Health route

- **GIVEN** Health Sync has written a completed Huawei Health workout to Health Connect and the user allows exercise reads
- **WHEN** the app refreshes connected workouts
- **THEN** the workout is available in the fitness timeline with its recorded time, duration, type or title, and source

#### Scenario: Continue with exercise permission only

- **WHEN** the user grants exercise permission and declines heart-rate permission
- **THEN** completed workouts remain available to import
- **AND** their heart-rate fields are empty

#### Scenario: Keep using the journal without a connection

- **WHEN** the user declines exercise access or Health Connect is unavailable
- **THEN** the app shows the connection state and the user can still log cardio and sport manually

### Requirement: Preserve available watch workout detail

The app SHALL retain available source identifiers, time, duration, workout type or title, and permitted heart-rate details associated with the workout. When the platform supplies a generic type, the user SHALL be able to set the activity label for their history.

#### Scenario: Label a generic pickleball workout

- **WHEN** a pickleball session appears in Health Connect with a generic workout type
- **THEN** the user can label it Pickleball and the app preserves its imported source and time
- **AND** the session shows heart-rate detail when available and permitted

### Requirement: Refresh connected workouts without duplicates

The app SHALL refresh connected workouts within the permitted range while import remains enabled. An imported record SHALL keep its identity across repeated reads. The user SHALL be able to turn off future reads and remove imported records from their fitness history.

#### Scenario: Refresh after a new workout

- **WHEN** a refresh reads a previously imported activity and one new activity
- **THEN** both are visible once in the timeline
- **AND** any user-edited label on the earlier activity persists

#### Scenario: Turn off the connection

- **WHEN** the user disables connected workout import
- **THEN** future refreshes stop reading activity data and the user can manage their existing imported entries
