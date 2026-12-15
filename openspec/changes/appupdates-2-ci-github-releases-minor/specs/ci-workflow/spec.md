# Spec Delta

## MODIFIED Requirements

### Requirement: Isolated checks
CI checks SHALL use read-only repository access and run without application secrets, production Firebase access or a live model. Only a separate owner-approved stable release workflow SHALL receive signing secrets in its protected release environment and contents write access for publication. It SHALL receive no Firebase configuration, Jev key or App Check debug token.

#### Scenario: An external contribution runs
- **WHEN** CI runs on a fork PR
- **THEN** Firebase operations use local emulators with `demo-fitness-journal` and the job receives no repository write permission

#### Scenario: Unapproved release
- **WHEN** a release awaits owner approval or fails tag eligibility checks
- **THEN** no job obtains signing secrets or publishes assets

#### Scenario: Approved release
- **WHEN** the owner approves an eligible release
- **THEN** only the protected signing job receives signing material and only the publication job receives repository write access
