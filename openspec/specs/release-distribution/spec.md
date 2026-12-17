# release-distribution Specification

## Purpose

Defines how Pawisdom release APKs are signed, checked and distributed. Every release must update the previous one, and no published build may carry the owner's Firebase project or anyone's credentials.

## Requirements

### Requirement: Dedicated release signing key
Release builds SHALL be signed with the project's release key, which is read from a signing properties file and a keystore kept outside source control. Release builds SHALL NOT be signed with a debug key.

#### Scenario: Release build with signing configured
- **GIVEN** the signing properties name a readable keystore, a key alias and their passwords
- **WHEN** a release APK is built
- **THEN** the APK verifies with the release certificate as its only signer
- **AND** that signer is not an Android debug certificate

### Requirement: Release builds fail without signing configuration
A release build SHALL fail before it produces an APK when the signing properties file is missing, lacks a value or names a keystore that does not exist. The failure message SHALL name the problem without revealing any password. Debug builds SHALL NOT need release signing.

#### Scenario: No signing properties
- **GIVEN** no signing properties file exists
- **WHEN** a release APK is built
- **THEN** the build fails with a message naming the missing file
- **AND** no release APK is produced

#### Scenario: Incomplete signing properties
- **GIVEN** the signing properties file has no key alias
- **WHEN** a release APK is built
- **THEN** the build fails with a message naming the missing value

#### Scenario: Keystore missing
- **GIVEN** the signing properties name a keystore file that does not exist
- **WHEN** a release APK is built
- **THEN** the build fails with a message naming the keystore path

#### Scenario: Debug build without signing
- **GIVEN** no signing properties file exists
- **WHEN** a debug APK is built, as CI does
- **THEN** the build succeeds

### Requirement: Signing continuity
Every release of `dev.diskard.pawisdom` SHALL be signed by the same release certificate, and that certificate's SHA-256 fingerprint SHALL be recorded in the repository. The release check SHALL reject an APK whose signer does not match the recorded fingerprint.

#### Scenario: Update over an earlier release
- **GIVEN** a release build is installed on a device
- **WHEN** a later release build with a higher version code is installed over it
- **THEN** Android installs it as an update
- **AND** the app keeps its local data and permissions

#### Scenario: APK signed with another certificate
- **WHEN** the release check runs on an APK signed with any other certificate, including a debug certificate
- **THEN** the check fails and shows the expected and actual fingerprints

### Requirement: Signing material stays out of source control
The release keystore and the signing properties file SHALL NOT be committed. Git SHALL ignore them wherever they sit in the working copy. The build and the release tools SHALL NOT print keystore or key passwords.

#### Scenario: Signing files in the working copy
- **GIVEN** `key.properties` and a `.jks` keystore exist in the repository root and in `android/`
- **WHEN** the developer runs `git status`
- **THEN** git does not offer to track any of them

### Requirement: Published builds carry no Firebase configuration or credentials
An APK intended for public download SHALL contain no Firebase client configuration, no Jev API key and no App Check debug token. The release check in public mode SHALL fail when it finds any of them. It SHALL name what it found and where, without printing the value.

#### Scenario: Public check on a personal build
- **GIVEN** a release APK built with the owner's Firebase client configuration
- **WHEN** the release check runs in public mode
- **THEN** it fails, naming the Firebase configuration it found and the APK entry that contains it
- **AND** its output does not contain the configuration values

#### Scenario: Public check on a build without configuration
- **GIVEN** a release APK built without any Firebase client configuration
- **WHEN** the release check runs in public mode
- **THEN** it finds no Firebase configuration, Jev key or debug token, and passes

### Requirement: Personal builds are labelled and kept private
A release APK built with a Firebase client configuration SHALL be treated as a personal build. The release tooling SHALL name its file as personal. A personal build SHALL still contain no Jev key and no App Check debug token. It SHALL be installed only on its owner's devices, directly and not through any public download.

#### Scenario: Build a personal release
- **WHEN** the owner builds a personal release with their local Firebase client configuration
- **THEN** the APK's file name marks it as personal
- **AND** the release check confirms the recorded release signer and finds no Jev key or App Check debug token

### Requirement: Public releases require a runtime Firebase connection
No APK SHALL be published for public download while the app can only use a Firebase project compiled into the build. Public distribution SHALL wait until users can connect the app to their own Firebase project at runtime.

#### Scenario: Public release before a runtime connection exists
- **GIVEN** the app can only use the Firebase project chosen when it was built
- **WHEN** someone prepares a public release
- **THEN** no APK is published for public download
- **AND** personal builds stay limited to direct installs on their owner's devices

### Requirement: Owner-only Firebase project
The Firebase project behind a personal build SHALL refuse new accounts from the app and from any other client. Accounts that already exist in it SHALL keep signing in.

#### Scenario: Someone tries to create an account
- **GIVEN** a personal build connected to its owner's Firebase project
- **WHEN** someone chooses **Create an account** and submits a new email address and password
- **THEN** the app shows an error
- **AND** no account is added to the project

#### Scenario: Owner signs in
- **GIVEN** the project refuses new accounts
- **WHEN** the owner signs in with their existing account
- **THEN** the journal opens with their saved notes

### Requirement: Eligible stable tags
Publication SHALL require a stable vMAJOR.MINOR.PATCH tag that only the owner can create, reachable from main, runtime connection support, and a version and Android version code higher than the previous public release. The code SHALL also exceed every code issued to a private personal, bridge or repair build.

#### Scenario: Ineligible revision
- **WHEN** a tag is a prerelease, points outside main history, lacks runtime setup, reuses a published version or code, or carries a code at or below the private high-water mark
- **THEN** no public release is created

### Requirement: Owner release request
A release SHALL start only at the owner's request, by the owner or an agent acting on an explicit release request. The release script SHALL tag the tip of main as v<pubspec version> only after the protections and eligibility checks pass, and push only that tag. No reviewer approval SHALL be required after the tag is pushed.

#### Scenario: Release requested
- **WHEN** the owner requests a release and the version on main is eligible
- **THEN** the script pushes only that tag and the workflow publishes the release without waiting for approval

#### Scenario: Next version requested
- **WHEN** the owner requests a major, minor or patch release
- **THEN** the next version and a code above main, every published code and the private high-water mark are computed for the pubspec bump

#### Scenario: Release not possible
- **WHEN** a check fails, the run is a dry run, or a PR is merged without a release request
- **THEN** no tag is created or pushed

### Requirement: Complete public release
Each stable GitHub Release SHALL include nonempty notes, one verified universal pawisdom-<version>+<code>-public.apk and its matching .apk.sha256 file. Published assets SHALL never be overwritten.

#### Scenario: Package passes
- **WHEN** the signed APK passes the public checks and its embedded version matches the tag and file name
- **THEN** both assets and notes become visible together as a stable release

#### Scenario: Incomplete release
- **WHEN** verification fails, an asset is missing or upload is interrupted
- **THEN** the incomplete release stays unpublished and the previous stable download remains available

#### Scenario: Promotion outcome is uncertain
- **WHEN** the promotion request or latest-release verification fails after promotion was attempted
- **THEN** the publisher reads the specific release and latest state without changing published assets, reports whether publication succeeded, and requires checking the existing release before retrying if the outcome remains unknown

#### Scenario: Protections preflight passes
- **WHEN** the read-only preflight reports matching active tag rules and a configured environment
- **THEN** the owner still verifies the ruleset bypass lists in GitHub UI before the first release

### Requirement: Immutable published releases
The repository SHALL keep release immutability on, so a published release's assets and tag can't change. The release script SHALL tag only after reading the setting as on with the owner's access, and SHALL fail closed when it can't read it. The release workflow SHALL stop before signing when it reads the setting as off; when its token can't read the setting, the owner's preflight SHALL be the binding check.

#### Scenario: Immutability off
- **WHEN** release immutability is off
- **THEN** the release script creates no tag, and a release workflow that reads the setting signs and publishes nothing

#### Scenario: Owner preflight can't read the setting
- **WHEN** the release script's protections check can't read release immutability
- **THEN** it reports the setting as unreadable and creates no tag

#### Scenario: Workflow token can't read the setting
- **WHEN** the release workflow's token can't read release immutability
- **THEN** the eligibility summary notes that the owner's preflight checked it, and the remaining protections and eligibility checks decide whether the run continues
