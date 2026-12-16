# Design

## Context

tool/build_release.sh public already runs tool/check_apk.sh and derives filenames from APK metadata. The current workflows run checks with read-only access. The release path needs a narrow exception.

## Goals / Non-Goals

Produce one complete stable release at a time. Preserve merge checks, private distribution rules and the existing signing identity. Exclude preview tracks and store delivery.

## Decisions

1. Filter tag pushes, then validate canonical numeric vMAJOR.MINOR.PATCH with no suffix. Resolve annotated tags to commits, fetch full main history and require ancestry. Protect tag creation, edits and deletion so only the owner can create a release tag. Check the exact revision for runtime connection support through ancestry from the runtime connection merge and a public-build setup smoke test. Reject tags predating that capability.
2. Serialize releases. Compare numeric version tuples to published history. Pass the tag without v as build name and the reviewed pubspec.yaml build number as build code. Require a positive Android-valid integer above published codes and the private high-water mark from issue017-appupdates-1-feature-runtime-firebase-minor. That mark covers every personal, bridge and repair code, so a repaired device still sees the next release as an upgrade. Read the mark from current main. Avoid deriving codes from workflow retries. Fail closed if history or the mark cannot be verified.
3. Use a read-only preflight and a release environment that gives signing secrets only to release-tag deployments. The owner-created tag is the approval: no required reviewer pauses the run. Pin actions, check out the verified SHA without persisted credentials, restore only signing files under RUNNER_TEMP with restricted access, set PAWISDOM_KEY_PROPERTIES and run the existing public script. Remove temporary files even on failure. Transfer only the checked pair and digest through a run-specific artifact.
4. A separate publication job with contents write and no signing secrets rechecks tag identity, version ordering, run digest and exact asset names. Create a draft with reviewed or generated notes, upload both files and verify the remote pair before marking stable and latest. This prevents the updater discovering a partial pair. Treat the promotion request as a point of no return: after any attempted promotion, reconcile the specific release and latest state with reads only. Report confirmed publication separately from latest-verification failure, and report unknown when reconciliation is unavailable. Never replace published assets.
5. Release on request. tool/release_tag.sh tags the tip of origin/main as v<pubspec version>, runs the protections and eligibility checks locally, then pushes only that tag; a dry run or failed check pushes nothing. `tool/release.py next` computes the next major, minor or patch version and a code above main, published codes and the mark for the pubspec bump. On an explicit release request, the shared merge-pr skill merges the bump PR, waits for main CI, runs the script and watches the run; a bare merge never releases. Codes stay in pubspec.yaml: codes derived from tags would collide with repair codes allocated between releases.

## Risks / Trade-offs

- Without a reviewer pause, anyone who can create a release tag can sign a build. Tag rulesets limit tag creation to the owner, the environment admits only release tags, and the tagged commit must already be on main, which only reviewed merges reach. The release script runs the same checks before pushing. Disable publication if protections are unavailable.
- An agent can start a release. The merge-pr release mode acts only on an explicit release request and stops on any failed check.
- A failed upload can leave a draft. Verify ownership and digest before resuming or discard the unpublished draft.
- A promotion response or latest lookup can fail after GitHub has made the release public. Reconcile without writes, and require a manual check before retrying when state remains unknown.
- The read-only ruleset API omits bypass actors. The preflight verifies matching active rule types only; the owner must separately inspect ruleset bypass lists in the UI.

## Migration Plan

Dry-run with fixtures first. Configure protections and secrets separately, then release with tool/release_tag.sh. Release only after runtime setup and migration checks pass. Disable the workflow to halt distribution and ship corrections with higher versions.
