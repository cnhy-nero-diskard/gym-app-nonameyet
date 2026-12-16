# firebase-connection Specification

## Purpose

Let each installation use a prepared Firebase project while keeping workout accounts and cached data isolated.

## Requirements

### Requirement: Read-only project discovery
An unconfigured public installation SHALL offer Google discovery with firebase.readonly and local google-services.json import. Setup SHALL discard management tokens on every exit and keep journal authentication independent.

#### Scenario: Choose an accessible project
- **WHEN** the user grants access and selects a project
- **THEN** Pawisdom retrieves the configuration for dev.diskard.pawisdom, shows the project identity for confirmation and requires separate journal authentication before showing workouts

#### Scenario: Discovery cannot finish
- **WHEN** access is denied, cancelled or unavailable, or the project lacks the registered package
- **THEN** setup explains the outcome, offers retry and file import and leaves saved settings unchanged

### Requirement: Validated device configuration
Both paths SHALL require a matching Android client with consistent project ID, app ID, sender number and API key. Pawisdom SHALL reuse confirmed settings across restarts and upgrades without repeating Google authorization. A public installation SHALL NOT infer which project legacy personal-build data belongs to. A migration SHALL be complete only after legacy local state is scoped to its project and the active account's pending writes have synced.

#### Scenario: Import without Google access
- **WHEN** a user confirms a valid matching client from a multi-client file
- **THEN** only the required configuration is saved locally and the next launch uses that project

#### Scenario: Invalid configuration
- **WHEN** the file is malformed, ambiguous, incomplete or mismatched
- **THEN** the user sees a corrective error without replacing a working configuration or exposing values in logs

#### Scenario: Upgrade from a personal build
- **WHEN** the owner confirms migration in a private transition build, waits for pending writes to sync and upgrades to the public APK
- **THEN** the same project remains selected and existing journal data stays accessible to the same authenticated account

#### Scenario: Upgrade that skips the transition build
- **WHEN** the public APK starts over personal-build data without a completed migration, including a transition build interrupted or still offline before its pending writes synced
- **THEN** Pawisdom shows a migration gate before connecting to Firebase, offers no other project and leaves the legacy data unread and intact
- **AND** a higher-code transition build installed over it without uninstalling restores the original project with its pending writes

### Requirement: Project isolation
Disconnect SHALL stop every writer before checking pending writes, then sign out and remove the active connection. No project SHALL expose another project's pending writes, cached workouts, local state or credentials. Changing the active project SHALL never reuse Firebase services initialized for another configuration. Migration and disconnect SHALL resume after process death with the configuration they started with.

#### Scenario: Pending offline edits
- **WHEN** a user attempts to disconnect with unsynced changes
- **THEN** Pawisdom preserves the connection and asks the user to sync before disconnecting

#### Scenario: Late writes during disconnect
- **WHEN** a model response, debounced preview or listener callback completes after disconnect has begun
- **THEN** it writes nothing, including after a disconnect that cannot settle in time keeps the connection
- **AND** the kept connection resumes listeners and pending retries once, without stale or duplicate writes

#### Scenario: Same account identifier in two projects
- **WHEN** the user disconnects and connects a different project with the same user ID
- **THEN** only the new project's data, AI settings, rest timer and health import state appear, including after restart

#### Scenario: Switching back and forth
- **WHEN** the user switches from one project to another and back, or connects a different project after a failed setup or an interrupted disconnect
- **THEN** each project starts in a fresh process and its services and journal use only the confirmed project

#### Scenario: Process death during migration or disconnect
- **WHEN** the app stops at any point while migrating or cleaning up after disconnect
- **THEN** the next launch resumes that step with its original configuration before showing any journal, and never connects another project midway

### Requirement: Non-destructive migrated-cache recovery
When migration cannot determine whether signed-out accounts left queued writes, disconnect SHALL preserve Firestore persistence rather than block switching or delete those writes. The uncertainty SHALL remain durable across disconnect and reconnection; project-specific Firestore persistence SHALL remain isolated by Firebase project.

#### Scenario: Migrated cache has unverified signed-out queues
- **WHEN** the signed-in account's pending writes have synced but a migrated installation cannot verify writes queued by accounts already signed out
- **THEN** Pawisdom allows disconnect and switching projects without clearing Firestore persistence, preserves the uncertainty across restart, and keeps the cache isolated to its Firebase project
- **AND** signing in to an original account while online can recover that account's queued changes before another safe disconnect
