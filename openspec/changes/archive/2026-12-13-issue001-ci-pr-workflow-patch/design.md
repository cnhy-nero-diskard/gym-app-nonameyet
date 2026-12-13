# Design

## Context

The public repository has Actions enabled and no active protection on `main`. The local rules script verifies that emulator hosts are present. The backend starts listening on import and rejects unknown routes and missing credentials before calling external services. Three tracked skill directories contain separate versions of the shipping instructions.

## Goals / Non-Goals

Keep check results reproducible from a clean checkout and separate the contributor's GitHub permissions from the runner's. Release signing, publishing, live Firebase configuration and model evaluation remain outside this change.

## Decisions

### Three independent jobs

Use `.github/workflows/ci.yml` on pull requests targeting `main` and pushes to `main`. Keep job names stable and unique across workflows. Avoid path filters so documentation and dependency PRs also report every required check. Parallel jobs give more precise feedback than a combined job.

- **Flutter** pins Flutter 3.50.1 stable, caches pub and Gradle using lockfiles and build inputs, resolves packages, checks formatting, analyzes, tests and builds a debug APK.
- **Firestore rules** uses Node 22, JDK 21 and a pinned Firebase CLI to run the existing owner check under Auth and Firestore emulators.
- **Backend** uses Node 22 and the committed npm lockfile. Start the service in a child process on loopback with the demo project, bound startup time and guaranteed cleanup. Check GET /unknown returns 404 and unauthenticated POST /interpret returns 401. This exercises startup and routing even without model credentials, while an empty test run would miss startup failures.

Use ordinary pull request events with read-only contents permission and no persisted checkout credentials. Keep privileged operations such as opening PRs and managing rulesets outside Actions.

### Device tests run separately

Schedule a second workflow at 18:17 UTC daily (02:17 Manila) and allow manual dispatch. Start an Android emulator on a Linux runner with hardware acceleration, wait for boot, then run the full integration suite under the same Firebase emulators with USE_FIREBASE_EMULATORS enabled. Manual-only runs can miss regressions, while running on every PR adds emulator startup time to the merge path.

### Branch and PR lifecycle

When starting on clean main, autoship creates a branch named for the change. Reuse an existing suitable checked-out change branch, including a worktree branch. Stop on ambiguous collisions, unsafe upstreams or unrelated overlapping edits. Worktree creation continues to reject protected destinations and leaves the original checkout alone. Verify the push destination before each checkpoint.

After successful implementation and final push, find the PR by head and base, open it ready for review or mark an existing draft ready. Report the URL and leave merging to the user. On failure report the pushed branch and retry only the handoff. Preserve dry-run and no-push behavior. An early draft would trigger checks on every intermediate checkpoint.

### Enforce checks on main

Use one active branch ruleset with no bypass actors, no deletion or force pushes, a PR requirement with zero approvals and strict required checks from GitHub Actions. This permits a solo maintainer to merge while protecting against accidental direct updates. Match the actual check names recorded on the first PR.

## Risks / Trade-offs

- A mismatched check name can block every PR. Verify reported names before activating the ruleset and coordinate future renames.
- Nightly failures can surface after merge. Document manual runs for risky device changes and link failed runs in follow-up reports.
- Skill copies can drift. Review equivalent instructions across .agents, .claude and .opencode together.

## Migration Plan

1. Open the implementation PR from the feature branch. Demonstrate a failing formatting check in a temporary commit, restore it with a follow-up commit and verify all three jobs pass.
2. Activate the ruleset after check discovery and before manual merge. Verify the current PR meets the rules and record the settings in the PR.
3. After merge verify push CI, dispatch the device workflow from main and confirm the nightly schedule. Track these as post-merge checks so the PR can open before they run.
4. For rollback, adjust affected required check names before reverting a workflow through a PR. Retain the PR requirement and restore the intended checks once repaired.
