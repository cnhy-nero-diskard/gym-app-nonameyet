# Spec Delta

## ADDED Requirements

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
