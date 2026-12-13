# Proposal

## Why

[Issue #1](https://github.com/cnhy-nero-diskard/gym-app-nonameyet/issues/1) identifies a gap in how changes reach `main`. Contributors can push directly without running the local checks, and autoship explicitly permits that path.

## What Changes

- Require a pull request and passing Flutter, Firestore rules and backend checks before merging into `main`. Repeat the checks after each push to `main`.
- Add backend HTTP smoke coverage and run Android integration tests nightly and on demand.
- Have autoship create or reuse a short-lived branch, push checkpoints and open a ready-for-review PR on completion. A person decides when to merge.
- Align the worktree instructions, publish local check commands, add a short PR template and schedule weekly dependency updates.

## Capabilities

### New Capabilities

- `ci-workflow` covers automated verification, branch protection, PR handoff and maintenance checks.

### Modified Capabilities

## Impact

This affects GitHub Actions, repository rules, backend tests, contributor documentation and the skills used by Codex, Claude and OpenCode. The public repository can use GitHub rulesets. CI uses disposable demo data with no production credentials. No prerequisite changes or application API changes are required.
