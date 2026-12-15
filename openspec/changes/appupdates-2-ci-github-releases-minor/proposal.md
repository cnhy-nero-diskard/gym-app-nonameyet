# Proposal

## Why

The local public build tool produces checked files but users need a predictable, owner-approved source of stable updates.

## What Changes

- Publish a signed universal APK, matching checksum and notes from approved stable tags on main history.
- Enforce increasing versions and preserve isolation of ordinary checks.

## Capabilities

### New Capabilities


### Modified Capabilities
- `ci-workflow` scopes the release exception to isolated checks.
- `release-distribution` defines eligible releases and their assets.

## Impact

Adds a protected GitHub Actions workflow and release runbook using the existing public build and verification scripts. Signing material stays in the release environment.

Series `appUpdates`, step 2 of 3. Follows the distribution plan in [docs/release.md](../../../docs/release.md#distribution). [#17](https://github.com/cnhy-nero-diskard/pawisdom/issues/17) tracks the runtime prerequisite only.
Prerequisites — `issue017-appupdates-1-feature-runtime-firebase-minor`.
