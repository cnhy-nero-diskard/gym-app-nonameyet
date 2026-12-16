# Spec Delta

## ADDED Requirements

### Requirement: Eligible stable tags
Publication SHALL require owner approval, runtime connection support, a stable vMAJOR.MINOR.PATCH tag reachable from main, and a version and Android version code higher than the previous public release. The code SHALL also exceed every code issued to a private personal, bridge or repair build.

#### Scenario: Ineligible revision
- **WHEN** a tag is a prerelease, points outside main history, lacks runtime setup, reuses a published version or code, or carries a code at or below the private high-water mark
- **THEN** no public release is created

### Requirement: Complete public release
Each stable GitHub Release SHALL include nonempty notes, one verified universal pawisdom-<version>+<code>-public.apk and its matching .apk.sha256 file. Published assets SHALL never be overwritten.

#### Scenario: Approved package passes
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
- **THEN** the owner still verifies ruleset bypass lists and environment reviewer/admin-bypass settings in GitHub UI before approving a release
