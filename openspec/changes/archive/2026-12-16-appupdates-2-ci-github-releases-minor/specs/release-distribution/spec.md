# Spec Delta

## ADDED Requirements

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
