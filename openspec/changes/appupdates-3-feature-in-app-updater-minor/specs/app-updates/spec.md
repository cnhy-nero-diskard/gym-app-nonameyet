# Spec Delta

## Purpose

Let users discover and install verified stable Pawisdom releases without interrupting workout logging.

## ADDED Requirements

### Requirement: Stable discovery
Public builds SHALL check the official GitHub repository on launch at most once per rolling 24 hours and on demand from Settings regardless of Firebase state. Only complete stable releases with higher Android version codes qualify. There SHALL be no channel selector.

#### Scenario: Recent attempt
- **WHEN** a user launches twice within 24 hours and then checks manually
- **THEN** only the first launch and the manual action request release information

#### Scenario: No eligible update
- **WHEN** only drafts, prereleases or equal or older builds exist
- **THEN** manual checks report no stable update and automatic checks stay quiet

#### Scenario: Network unavailable
- **WHEN** discovery fails or is rate limited
- **THEN** startup and logging continue, and manual checks explain the failure and offer retry

### Requirement: User control
Pawisdom SHALL show version, notes and actions to download, defer or skip. It SHALL require explicit download consent and defer prompts and installation during active workouts.

#### Scenario: Later or skip
- **WHEN** the user selects Later or Skip this version
- **THEN** no APK downloads and automatic prompts wait until the next eligible check for Later or a newer version for Skip
- **AND** manual checks can still offer a skipped version

#### Scenario: Workout starts during download
- **WHEN** a download completes during a workout
- **THEN** installation waits until the workout ends and the user resumes the update

### Requirement: Verified Android handoff
Pawisdom SHALL show download progress and cancellation, verify SHA-256 against the corresponding asset, package identity, higher version code and matching installed signer, and require Android installation confirmation.

#### Scenario: Invalid or incomplete download
- **WHEN** cancellation, interruption or any verification failure occurs
- **THEN** the unusable file is discarded and the installer stays closed

#### Scenario: Installation declined
- **WHEN** permission is denied or Android confirmation is cancelled
- **THEN** the current app remains usable without repeated prompts and the user can retry

#### Scenario: Accepted upgrade
- **WHEN** the user approves the verified update through Android
- **THEN** the newer version opens with local settings and the Firebase connection preserved
