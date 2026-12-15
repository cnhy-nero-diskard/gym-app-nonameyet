# training-guidance Specification

## Purpose

Help the user choose an exercise and decide what to try today using their routine, gym equipment, and training history.

## Requirements

### Requirement: Flexible exercise routine

The app SHALL let the user paste a routine, review its exercise list, and reuse it in a workout. The user SHALL be able to choose an unfinished exercise in any order. An exercise SHALL count as completed when the user records the performed exercise in the note.

#### Scenario: Start at the nearest open station

- **GIVEN** a pasted routine lists three exercises
- **WHEN** the user chooses the third exercise first and later writes its completed sets
- **THEN** the app makes the third exercise active and checks it off when logged
- **AND** the other exercises remain available in the session

### Requirement: Editable gym equipment

The app SHALL let the user identify the equipment at their gym. The profile SHALL support distinct stations, aliases, and attachments, and accept available load increments when the user knows them.

#### Scenario: Identify two cable towers

- **WHEN** the user lists Tower A and Tower B and records wrist handles as an attachment
- **THEN** the app can identify each tower and the attachment when reviewing an exercise or suggesting a target

### Requirement: Suggest an unfinished exercise

The app SHALL offer a Next exercise from the unfinished routine using the current station and the user's equipment context. The user SHALL be able to choose another unfinished exercise and return to one they deferred.

#### Scenario: Continue at a shared station

- **GIVEN** leg curls remain in the routine and share a station with leg extensions
- **WHEN** the user completes leg extensions
- **THEN** Next suggests leg curls at the same station
- **AND** choosing a different movement leaves leg curls available for later

### Requirement: Suggest equipment-aware substitutions

The app SHALL let the user request an AI-assisted replacement when a station is occupied. A suggested replacement SHALL fit the intended movement or muscle group and use equipment the user lists as available. The suggestion SHALL be one of the exercises listed for the user's available, non-busy stations, and SHALL be shown with a reason. When no listed exercise clearly fits, the app SHALL report that no substitute was found. The user SHALL choose whether to add the replacement to the workout.

#### Scenario: Replace a movement with an occupied station

- **WHEN** the user marks a cable tower busy and accepts an alternative on a different station
- **THEN** the alternative becomes the planned movement for that item
- **AND** the note and history record the actual exercise and setup when the user logs it

#### Scenario: No listed exercise fits

- **GIVEN** the only exercises listed for available stations train a different movement or muscle group
- **WHEN** the user asks for a substitute
- **THEN** the app reports that no substitute was found
- **AND** the planned exercise stays unchanged

### Requirement: Show comparable prior sets

The app SHALL show the latest comparable completed sets and reported effort for the selected exercise. A comparison SHALL use known compatible equipment and any recorded attachment or setup that changes the load. The app SHALL make unavailable or unresolved history visible as such.

#### Scenario: Look up a specific cable setup

- **GIVEN** the user has logged raises on multiple towers and with different handles
- **WHEN** they select Tower B with wrist handles
- **THEN** the load and reps in Last time come from a completed session with that setup when one exists
- **AND** an inferred tower or a different handle cannot supply an increase target for that setup

### Requirement: Offer optional progression targets

The app SHALL use comparable recent results and available effort, workout notes, or recovery context to present an optional change with a reason. The plan SHALL show the number of sets and weight and reps for each set. A load increase SHALL use a known available increment. The user SHALL be able to use the suggestion or repeat their last comparable sets.

#### Scenario: Choose whether to try an increase

- **GIVEN** recent comparable sets indicate room to progress
- **WHEN** the app opens an exercise with targets based on its last completed sets
- **THEN** the user can see one proposed change, such as one extra rep on a particular set, and the reason for it
- **AND** accepting updates the planned target while selecting Repeat last time keeps the prior targets and dismisses further increases for that exercise today

#### Scenario: Start with limited history

- **WHEN** prior sets have an unresolved setup or incomplete values for the chosen exercise
- **THEN** the app indicates the missing evidence and offers the known history or allows a user-entered starting plan

### Requirement: Update remaining targets during rest

The app SHALL make the next target visible during rest and accept optional effort feedback after a set. New feedback MAY produce a proposal for remaining sets. Performed weights and reps SHALL come from the completed note line.

#### Scenario: Signal a hard set between sets

- **WHEN** the user taps Hard while resting after a set
- **THEN** the app can suggest a change to the next target with a reason
- **AND** the user can keep the existing target and record the whole exercise at the end

#### Scenario: Use the timer without effort input

- **WHEN** the user starts rest and supplies no new set notes or effort
- **THEN** the chosen next target remains usable during the glance
- **AND** completed sets are recorded when the user writes the exercise line
