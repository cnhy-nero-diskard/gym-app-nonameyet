# workout-interpretation Specification

## Purpose

Turn personal workout shorthand into editable sets, activities, and context while preserving the original note for later review.

## Requirements

### Requirement: Inline annotation and correction

The app SHALL show an automatic, AI-assisted interpretation in the note editor after a line is entered or edited. The preview SHALL preserve the source text, show unresolved fields, and support corrections. The app SHALL keep each annotation tied to the version of the line it describes.

#### Scenario: Edit while interpretation is in progress

- **WHEN** the user edits a weight while an earlier interpretation is pending
- **THEN** the original note editor shows the latest text immediately
- **AND** the interpretation for the earlier text is discarded when it arrives

#### Scenario: Correct an exercise alias

- **WHEN** the user corrects an interpreted exercise name
- **THEN** the corrected row is saved with its source text
- **AND** the user can explicitly save the correction as a rule for future notes

### Requirement: Personal rules and precedence

The app SHALL let the user edit personal shorthand rules and aliases used for live notes and imports. Explicit row values SHALL take precedence over scoped context and defaults. Approved interpretations SHALL remain available when rules change and can be reinterpreted through a user-initiated review.

#### Scenario: Apply a warm-up default to an explicit exception

- **GIVEN** the user usually records a 20-minute cardio warm-up
- **WHEN** an older note records 15 minutes of treadmill and 15 minutes of elliptical
- **THEN** its interpretation preserves both activities and their reported durations

### Requirement: Per-set shorthand

The app SHALL interpret an `x`-separated weight or rep sequence as values for successive sets and apply a single value across the applicable sets. The app SHALL use an explicit set count or an unambiguous sequence length before applying the user's three-set default. Weight units and `rps` SHALL be recognized in either order.

#### Scenario: Expand matching weight and rep sequences

- **WHEN** the user enters `Plated seated row 26.3x28.8x31.3kg 12x12x10rps`
- **THEN** the app shows 12 reps at 26.3 kg, 12 at 28.8 kg, and 10 at 31.3 kg

#### Scenario: Repeat a single value across two sets

- **WHEN** the user enters `12.5kg 12x10rps` or `57.9kgx57.9kg 12rps`
- **THEN** the first entry shows two sets with 12 and 10 reps at 12.5 kg
- **AND** the second shows two sets of 12 reps at 57.9 kg

#### Scenario: Apply the three-set default

- **WHEN** the user enters `12rps 10kg` with the three-set default and gives no set count elsewhere in the line
- **THEN** the preview shows three sets of 12 reps at 10 kg and identifies the set count as a default

#### Scenario: Interpret an unlabelled rep sequence

- **WHEN** the user enters `Leg press plated 20x15x15 95x115x115lbs`
- **THEN** the preview shows a plated leg press with 20 reps at 95 lb and two sets of 15 reps at 115 lb
- **AND** the source and inferred meaning of `20x15x15` are available for review

### Requirement: Review uncertain fields

The app SHALL preserve missing or conflicting values for review and identify any proposed inference. If the user saves a line with an unresolved field, the app SHALL retain the original text and the values it could establish.

#### Scenario: Review a missing unit or rep count

- **WHEN** one line contains `4.5x6.8 12x8rps` with an unknown weight unit and another contains three weights with no reps or applicable rep default
- **THEN** the first preview keeps the two weights and rep counts with the unit open
- **AND** the second retains three weights with reps open

#### Scenario: Review a probable rep typo

- **WHEN** the user enters `40x50x65lbs l14x10x8rps`
- **THEN** the preview can propose 14 for the first set's reps and flags that field for confirmation

### Requirement: Scoped equipment context

The app SHALL associate a session equipment note only with applicable exercises in that session. Explicit row equipment and attachments SHALL take precedence. Unknown setups and equipment inferred from clues such as load jumps SHALL be distinguishable from confirmed equipment.

#### Scenario: Keep tower defaults within the session

- **GIVEN** a `Cable tower A` heading applies to the session directly below it
- **WHEN** a cable lateral raise in that session has no tower label and a later session contains a row explicitly marked `cable tower B` with wrist handles
- **THEN** the first raise is associated with Tower A
- **AND** the explicit row is associated with Tower B and wrist handles
- **AND** the first session's tower heading has no effect on an unlabelled row in the later session

#### Scenario: Flag a possible change of station

- **WHEN** similar cable exercises show a large load change and their tower is unknown
- **THEN** the app can suggest checking the tower and shows the setup as unresolved until confirmed

### Requirement: Interpret exercise and session comments

The app SHALL retain comments and interpret effort, pain, and recovery observations as context linked to the relevant exercise or session. The interpretation SHALL preserve when an observation was reported and which facts are explicit.

#### Scenario: Preserve attempt context on a finished exercise

- **WHEN** the user enters `Bench press 10kg 12x12rps (nowhere close to 1 rep with 20kg)`
- **THEN** the preview shows two completed sets of 12 reps at 10 kg
- **AND** the 20 kg observation remains visible as context

#### Scenario: Preserve during- and after-exercise observations

- **WHEN** the user describes a set as `painful but no lingering aches`
- **THEN** the annotation preserves both the reported experience during exercise and the report about lingering aches

### Requirement: Reviewed historical note import

The app SHALL accept pasted historical notes and present proposed sessions and interpreted rows alongside the source. The user SHALL be able to correct boundaries, dates, and fields, and explicitly approve what enters history. Import retries SHALL preserve one result per approved session in the same batch.

#### Scenario: Review mixed sessions before approval

- **WHEN** the user pastes multiple workout blocks with mixed units and one missing date
- **THEN** the preview shows the proposed boundaries, original text, and interpreted data, with the missing date open for review
- **AND** the user can correct the preview or approve an undated session before it enters history

#### Scenario: Retry an interrupted import

- **WHEN** saving an approved batch is interrupted and the user retries it
- **THEN** every approved session is available once and retains its source and reviewed interpretation
