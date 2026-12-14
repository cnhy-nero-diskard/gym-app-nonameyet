# Spec Delta

## MODIFIED Requirements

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
