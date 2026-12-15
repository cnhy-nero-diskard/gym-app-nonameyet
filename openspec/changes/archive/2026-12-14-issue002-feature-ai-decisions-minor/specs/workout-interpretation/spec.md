# Spec Delta

## MODIFIED Requirements

### Requirement: Interpret exercise and session comments

The app SHALL retain comments and interpret effort, pain, and recovery observations as context linked to the relevant exercise or session. Each interpreted observation SHALL be a verbatim phrase from the note. The interpretation SHALL preserve when an observation was reported and which facts are explicit. A phrase the model is not confident about SHALL stay in the comment without being classified.

#### Scenario: Preserve attempt context on a finished exercise
- **WHEN** the user enters `Bench press 10kg 12x12rps (nowhere close to 1 rep with 20kg)`
- **THEN** the preview shows two completed sets of 12 reps at 10 kg
- **AND** the 20 kg observation remains visible as context

#### Scenario: Preserve during- and after-exercise observations
- **WHEN** the user describes a set as `painful but no lingering aches`
- **THEN** the annotation preserves both the reported experience during exercise and the report about lingering aches
- **AND** `painful` is shown as during the exercise and `no lingering aches` as after it

#### Scenario: Leave an uncertain phrase in the comment
- **WHEN** the model is not confident whether a comment phrase reports effort, a sensation during the exercise, or how the user felt afterwards
- **THEN** the phrase remains visible in the comment
- **AND** it is not shown as effort, during or after

## ADDED Requirements

### Requirement: Suggest a known exercise for an unnamed line
When the local parser finds no exercise name in a line, the app SHALL propose one of the user's known exercises, from saved aliases and gym moves, as an inferred value for review. It SHALL propose one only when the model is confident the line identifies it, and SHALL NOT propose a name that is not on that list.

#### Scenario: Name written after the numbers
- **GIVEN** `Lat pulldown` is one of the user's gym moves
- **WHEN** the user enters `12x10rps 40kg lat pulldown`
- **THEN** the preview proposes `Lat pulldown` as an inferred exercise for review
- **AND** the two sets at 40 kg keep their parsed values

#### Scenario: Line without any exercise clue
- **WHEN** the user enters `12x10rps 40kg`
- **THEN** the exercise remains unresolved for review
