# Proposal

## Why

Users currently transfer APKs manually. A stable release check lets them review and install a verified upgrade between workouts.

## What Changes

- Check at launch at most once per 24 hours and on demand in Settings.
- Show notes, defer or skip a version, and download only on request.
- Verify the APK before handing it to Android for confirmation. Exclude beta channels.

## Capabilities

### New Capabilities
- `app-updates` covers discovery, consent, verification and installation.

### Modified Capabilities


## Impact

Touches Flutter startup and Settings, local preferences, GitHub access and Android package installation. Requires no Firebase session or new backend.

Series `appUpdates`, step 3 of 3. Follows the distribution plan in [docs/release.md](../../../docs/release.md#distribution). [#17](https://github.com/cnhy-nero-diskard/pawisdom/issues/17) tracks the runtime prerequisite only.
Prerequisites — `issue017-appupdates-1-feature-runtime-firebase-minor`, `appupdates-2-ci-github-releases-minor`.
