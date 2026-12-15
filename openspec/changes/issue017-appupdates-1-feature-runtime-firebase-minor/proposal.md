# Proposal

## Why

A public APK currently opens a configuration error. Runtime setup lets each user connect a prepared Firebase project and keep that choice across upgrades.

## What Changes

- Offer read-only Google discovery and local google-services.json import with shared validation.
- Separate setup authorization from journal sign-in. Support disconnect and reconnection without mixing accounts or cached data.
- Require a private migration build for existing owners and gate public upgrades that skip it. Keep emulator startup and public APK checks intact.

## Capabilities

### New Capabilities
- `firebase-connection` covers setup, persistence, migration and isolation.

### Modified Capabilities


## Impact

Changes Flutter startup, account handling, Android OAuth integration and setup docs. Verify App Check against a second project. Project creation and offline storage from #16 remain separate.

Series `appUpdates`, step 1 of 3. Source [#17](https://github.com/cnhy-nero-diskard/pawisdom/issues/17).
Prerequisites — none.
