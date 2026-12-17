# Proposal

## Why

Release immutability keeps a published release's assets and tag from ever changing, but nothing checks that it stays on: if it were switched off, releases would carry on, silently mutable. The owner turned it on for the repository on 2026-12-17 and asked for the release protections check to require it.

## What Changes

- The protections check also requires release immutability. It fails when GitHub reports the setting off.
- Reading the setting needs admin access to the repository. The owner's preflight in the release script reads it with the owner's token and fails closed when it can't, like every other protection.
- The release workflow's token can never have admin access. Its Eligibility job runs the check in a workflow mode, where an unreadable setting is a note instead of a failure; a setting it can read as off still fails.
- The release runbook makes immutability a required setting and gives the local protections command a token.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `release-distribution`: a complete public release also requires release immutability, checked before tagging.

## Impact

- `tool/release.py` (`protections`, with a new `--workflow-token` option), `.github/workflows/release.yml` (passes the option), and `tool/release_tag.sh` (unchanged; its preflight is now the binding immutability check).
- Tests: the fake GitHub API, the protections, release tag and dry-run tests, and the workflow test.
- `docs/release.md`.
- GitHub repository setting: release immutability, already on. Releases published before 2026-12-17, such as v0.2.1, stay mutable.

No source issue: requested directly by the owner. Prerequisite: none; it extends the protections check from the archived `appupdates-2-ci-github-releases-minor`.
