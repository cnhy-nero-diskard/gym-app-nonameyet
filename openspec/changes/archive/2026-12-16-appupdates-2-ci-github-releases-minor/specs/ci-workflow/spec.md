# Spec Delta

## MODIFIED Requirements

### Requirement: Isolated checks
CI checks SHALL use read-only repository access and run without application secrets, production Firebase access or a live model. Only a separate stable release workflow, started by an owner-created release tag, SHALL receive signing secrets in its release environment, which admits only release-tag runs, and contents write access for publication. It SHALL receive no Firebase configuration, Jev key or App Check debug token.

#### Scenario: An external contribution runs
- **WHEN** CI runs on a fork PR
- **THEN** Firebase operations use local emulators with `demo-fitness-journal` and the job receives no repository write permission

#### Scenario: Ineligible release
- **WHEN** a release tag fails the protections or eligibility checks, or a workflow runs from anything other than a release tag
- **THEN** no job obtains signing secrets or publishes assets

#### Scenario: Eligible release
- **WHEN** the owner pushes an eligible release tag
- **THEN** only the protected signing job receives signing material and only the publication job receives repository write access
