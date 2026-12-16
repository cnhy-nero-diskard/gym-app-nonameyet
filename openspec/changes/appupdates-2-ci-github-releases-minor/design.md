# Design

## Context

tool/build_release.sh public already runs tool/check_apk.sh and derives filenames from APK metadata. The current workflows run checks with read-only access. The release path needs a narrow exception.

## Goals / Non-Goals

Produce one complete stable release at a time. Preserve merge checks, private distribution rules and the existing signing identity. Exclude preview tracks and store delivery.

## Decisions

1. Filter tag pushes, then validate canonical numeric vMAJOR.MINOR.PATCH with no suffix. Resolve annotated tags to commits, fetch full main history and require ancestry. Protect tag creation, edits and deletion. Check the exact revision for runtime connection support through a public-build setup smoke test and owner review. Reject tags predating that capability.
2. Serialize releases. Compare numeric version tuples to published history. Pass the tag without v as build name and the reviewed pubspec.yaml build number as build code. Require a positive Android-valid integer above published codes and the private high-water mark from issue017-appupdates-1-feature-runtime-firebase-minor. That mark covers every personal, bridge and repair code, so a repaired device still sees the next release as an upgrade. Read the mark from current main. Avoid deriving codes from workflow retries. Fail closed if history or the mark cannot be verified.
3. Use a read-only preflight and a protected release environment with owner approval for signing. Pin actions, check out the verified SHA without persisted credentials, restore only signing files under RUNNER_TEMP with restricted access, set PAWISDOM_KEY_PROPERTIES and run the existing public script. Remove temporary files even on failure. Transfer only the checked pair and digest through a run-specific artifact.
4. A separate publication job with contents write and no signing secrets rechecks tag identity, version ordering, run digest and exact asset names. Create a draft with reviewed or generated notes, upload both files and verify the remote pair before marking stable and latest. This prevents the updater discovering a partial pair. Treat the promotion request as a point of no return: after any attempted promotion, reconcile the specific release and latest state with reads only. Report confirmed publication separately from latest-verification failure, and report unknown when reconciliation is unavailable. Never replace published assets.

## Risks / Trade-offs

- A tag alone cannot prove a trustworthy workflow. Restrict the environment to release tags and require owner review of the SHA, workflow and scripts before approval. Disable publication if protections are unavailable.
- A failed upload can leave a draft. Verify ownership and digest before resuming or discard the unpublished draft.
- A promotion response or latest lookup can fail after GitHub has made the release public. Reconcile without writes, and require a manual check before retrying when state remains unknown.
- The read-only ruleset API omits bypass actors. The preflight verifies matching active rule types only; the owner must separately inspect ruleset bypass lists and environment reviewer/admin-bypass settings in the UI.

## Migration Plan

Dry-run with fixtures first. Configure protections and secrets separately. Release only after runtime setup and migration checks pass. Disable the workflow to halt distribution and ship corrections with higher versions.
