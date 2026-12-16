# Proposal

## Why

The local public build tool produces checked files but users need a predictable source of stable updates that only the owner can release.

## What Changes

- Publish a signed universal APK, matching checksum and notes from stable tags on main history that only the owner can create.
- Release on the owner's request without a manual approval step: a release script checks and tags main, and the shared merge-pr skill runs it when asked.
- Enforce increasing versions and preserve isolation of ordinary checks.

## Capabilities

### New Capabilities


### Modified Capabilities
- `ci-workflow` scopes the release exception to isolated checks.
- `release-distribution` defines eligible releases and their assets.

## Impact

Adds a protected GitHub Actions workflow, a release script and release runbook using the existing public build and verification scripts, and a release mode in the shared merge-pr skill. Signing material stays in the release environment, which admits only release-tag runs.

Series `appUpdates`, step 2 of 3. Follows the distribution plan in [docs/release.md](../../../docs/release.md#distribution). [#17](https://github.com/cnhy-nero-diskard/pawisdom/issues/17) tracks the runtime prerequisite only.
Prerequisites — `issue017-appupdates-1-feature-runtime-firebase-minor`.
