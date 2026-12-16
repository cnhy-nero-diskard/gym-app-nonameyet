# ci-workflow Specification

## Purpose


Give contributors repeatable checks and keep control of merges into `main` with a human maintainer.

## Requirements


### Requirement: Continuous checks
CI SHALL report separate Flutter, Firestore rules and Backend results for pull requests targeting `main` and pushes to `main`.

#### Scenario: A revision needs verification
- **WHEN** a PR opens, reopens or receives a commit, or a commit lands on `main`
- **THEN** Flutter checks formatting, analysis, unit and widget tests and a debug APK build
- **AND** Firestore rules checks owner isolation and Backend tests unknown routes and missing authentication

#### Scenario: A check detects a regression
- **WHEN** a required command fails, including a formatting violation
- **THEN** the corresponding job reports failure for that revision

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

### Requirement: Protected main branch
GitHub SHALL require an up-to-date PR passing all three checks to merge into `main`, with zero required approvals, no admin bypass and protection against force pushes and deletion.

#### Scenario: A merge is premature
- **WHEN** the PR is behind main or a required check is missing, pending or failing
- **THEN** GitHub blocks the merge

#### Scenario: Solo maintainer merges
- **WHEN** a mergeable PR is current and passes all required checks
- **THEN** the maintainer can merge without a second reviewer

#### Scenario: Direct update
- **WHEN** a contributor or administrator attempts to push directly to or delete `main`
- **THEN** GitHub refuses the operation

### Requirement: Automated PR handoff
Autoship and worktree automation SHALL keep checkpoints on short-lived branches and hand completed work to a human through a ready-for-review PR into `main`.

#### Scenario: Autoship starts on main
- **WHEN** normal autoship begins on `main`
- **THEN** it creates a feature branch before changes and pushes checkpoints only to the matching remote branch

#### Scenario: Implementation completes
- **WHEN** the final checkpoint is pushed successfully in normal mode
- **THEN** automation opens or reuses a single ready-for-review PR and reports its URL without merging or enabling auto-merge

#### Scenario: Local-only operation
- **WHEN** dry-run or no-push mode is selected
- **THEN** automation neither pushes nor opens or updates a PR

### Requirement: Android integration coverage
The Android device suite SHALL run nightly and on manual dispatch independently of the merge requirements.

#### Scenario: A device test fails
- **WHEN** a scheduled or manually requested run fails on the Android emulator
- **THEN** the device workflow reports failure without blocking PR merges

### Requirement: Dependency maintenance
Dependabot SHALL check pub, backend npm, Android Gradle and GitHub Actions dependencies weekly.

#### Scenario: An update is proposed
- **WHEN** Dependabot opens a dependency PR
- **THEN** the same three required checks run before merge
