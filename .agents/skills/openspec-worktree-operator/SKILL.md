---
name: openspec-worktree-operator
description: Create and manage isolated Git worktrees for autonomous OpenSpec implementation with autoship commit-and-push. Use when the agent should start a branch worktree, apply an OpenSpec proposal in an isolated worktree, inspect worktree status, prepare a handoff, hand off a ready PR, or clean up a completed OpenSpec worktree.
allowed-tools: Bash(git:*), Bash(gh:*), Bash(openspec:*), Bash(powershell:*)
license: MIT
compatibility: Requires Git and openspec CLI; gh CLI optional.
metadata:
  author: openspec
  version: "1.1"
---

# OpenSpec Worktree Operator Skill

## Overview
This skill manages isolated Git worktrees for applying OpenSpec proposals. All implementation
work is isolated to the worktree, protecting the original repository state.

Run autoship inside the selected feature worktree only. In normal mode push each checkpoint and hand off one ready PR into main. Both local-only flags prohibit all remote writes throughout.

## Supported Commands

### 1. Create & Autoship in a Worktree
**Syntax:**
- `start branch <branch> apply proposal <proposal> [--dry-run] [--no-push]`
- `start branch <branch> from current apply proposal <proposal> [--dry-run] [--no-push]`
- `start branch <branch> from <base> [--dry-run] [--no-push]`

- `--dry-run`: run the full workflow but stop short of `git commit` / `git push`;
  print the commits and pushes that would have been made.
- `--no-push`: commit locally at checkpoints but skip all pushes.

**Flow:**
1. Run planning gate (detect repo-root, current branch, worktree list, status)
2. Refuse if `<branch>` is protected (`master`, `main`, `release/*`, `hotfix/*`, `prod/*`) or detached HEAD base
3. Create isolated worktree at sibling path: `<parent>/<repo-name>-<sanitized-branch>`
4. Provision local environment (report outcome)
5. If proposal specified: run the autoship apply loop **inside the worktree**
   (select change, preflight safety gate, task-by-task implement + checkpoint commit + push)
6. Announce on entry: `"Autoshipping proposal <proposal> in worktree <worktree-path> on branch <branch> — commits and pushes will happen automatically."`
7. Report worktree path, branch, base, shipped checkpoints, and push status clearly

### 2. Status Check
**Syntax:** `status`

**Actions:**
- Detect repo root (`git rev-parse --show-toplevel`)
- Show current branch (`git branch --show-current`)
- List worktrees (`git worktree list --porcelain`)
- Show status (`git status --short --branch`)
- Do NOT mutate anything

### 3. Handoff Prompt
**Syntax:** `handoff branch <branch>`

**Output format:**
```
Open <worktree-path>. Autoship proposal <proposal> on branch <branch>.
Stay inside this worktree. Checkpoints commit and push to origin/<branch>
automatically after each task (no prompts). Do not switch branches in the
original repo. Flags: [--dry-run] [--no-push] if requested.
```

### 4. PR handoff

For `pr branch <branch>`, `create pr branch <branch>`, `ready pr branch <branch>`
and normal completion, run the destination checks below in the selected worktree.

Only in normal mode after the final successful push, verify the remote head
matches local HEAD. Query open PRs in the origin repository by exact head
repository, branch and base `main`. Stop on ambiguity or a failed lookup.
Reuse a matching ready PR, mark a matching draft ready with `gh pr ready <number>`,
or create one ready for review with `gh pr create --base main --head <branch>`
only when none exists. Use the repository template, issue, change summary and
actual validation results. Verify readiness and report the URL. Never merge a
PR or enable auto-merge. A human merges after required checks pass.

On failure report the pushed branch, hash and error. Retry only this handoff,
starting with the lookup even after an uncertain creation result. With
`--dry-run` or `--no-push`, perform no remote writes, including PR creation,
edits or readiness changes. Report the local outcome instead.

### 5. Cleanup Worktree
**Syntax:**
- `cleanup branch <branch>`
- `cleanup branch <branch> force`

**Flow:**
1. Fetch origin for fresh remote-tracking refs
2. Verify branch is merged into origin/master or origin/main
3. Check `git status --short --branch` in worktree
4. **Refuse** if unmerged or dirty (unless force)
5. Remove worktree: `git worktree remove <worktree-path>`
6. Delete local branch: `git branch -d <branch>`
7. Refresh remote base refs with `git fetch`

## Planning Gate (Before Any Mutation)

Before creating, inspecting, or removing a worktree, always:

1. **Detect repo-root:**
   ```bash
   git rev-parse --show-toplevel
   ```
2. **Detect current branch:**
   ```bash
   git branch --show-current
   ```
3. **List active worktrees:**
   ```bash
   git worktree list --porcelain
   ```
4. **Check repo status:**
   ```bash
   git status --short --branch
   ```
5. **Verify safety:**
   - Is `<branch>` already checked out elsewhere? (REFUSE if yes)
   - Does `<worktree-path>` already exist? (REFUSE if yes)
   - Can base be verified? (REFUSE if ambiguous)
   - Is `<branch>` protected (`master`, `main`, `release/*`, `hotfix/*`, `prod/*`)? (REFUSE autoship if yes)

Never switch branches in the original worktree.

## Worktree Creation

**Path derivation:**
```
<parent-of-repo-root>/<repo-name>-<sanitized-branch>
```
Sanitize `<branch>` for folder names: replace `/`, `\`, `:`, whitespace with `-`.

**Fetch before creating:**
```bash
git fetch origin
```

**Creation paths (choose exactly one):**

New local branch:
```bash
git worktree add --no-track -b <branch> <worktree-path> <base>
```
Existing local branch (not checked out elsewhere):
```bash
git worktree add <worktree-path> <branch>
```
Existing origin branch (when clearly intended):
```bash
git worktree add --track -b <branch> <worktree-path> origin/<branch>
```

## Provision Local Environment

After creating the worktree, provision safe local files (e.g., `local.properties`, `android/local.properties`):

1. Copy from original repo only if safe:
   - File must be git-ignored or untracked
   - Never copy `.env`, keystores, credentials, signing files
2. Verify ignored status:
   ```bash
   git -C <worktree-path> status --short --ignored
   ```
3. SDK provisioning (Android projects):
   - If `local.properties` exists in original and repo is Android project, preserve `sdk.dir` value
   - If SDK path unavailable, set `ANDROID_HOME` environment variable
   - Report outcome clearly (copied/created/provided via env/failed)

Report provisioning status before applying changes.

## Autoship Autonomy Contract (inside the worktree)

Proceed without repeated approval inside the selected worktree. Retain the
requested branch and flags throughout. Dry-run skips commits and pushes.
No-push permits local commits only.

Before implementation, every commit and every push, verify the selected feature
branch with `git branch --show-current`. Stop on detached HEAD, branch changes,
protected destinations (including `main`, `master`, `release/*`, `hotfix/*` and
`prod/*`), ambiguous ownership or unrelated commits. Verify the fetch and all
push URLs of origin identify the intended repository. Check branch remote and
merge configuration even if the tracking ref is missing. Accept only an unset
upstream or `origin/<branch>` matching the local name. Stop on unsafe redirects,
mirror configuration or mismatches. Never retarget an unsafe upstream.

Use `git push --no-follow-tags -u origin HEAD:refs/heads/<branch>` on first push
and omit `-u` thereafter. Apply the same checks and explicit destination when
delegating. Never push in either local-only mode.

## OpenSpec Apply Loop (inside the worktree)

All commands run with `git -C <worktree-path>` or with cwd set to `<worktree-path>`. Never run task work in the original repo.

1. Inspect proposal: `openspec/changes/<proposal>`. If the name is ambiguous, run `openspec list --json` and ask once — the only sanctioned early pause.
2. `openspec status --change "<proposal>" --json` — understand the schema.
3. `openspec instructions apply --change "<proposal>" --json` — get contextFiles, progress, task list, `context`, and `operationGuidance`. Handle `blocked` / `all_done` the same way `openspec-apply-change` does.
4. Read every context file listed in `contextFiles` before implementing.
5. Worktree preflight safety gate (run once before the first task, re-verify cheaply per checkpoint):
   - Repo root: `git -C <worktree-path> rev-parse --show-toplevel` (fail = hard blocker)
   - Branch: `git -C <worktree-path> branch --show-current` (must equal `<branch>`; detached HEAD or mismatch = hard blocker)
   - State: `git -C <worktree-path> status --short --branch` — note pre-existing dirty files unrelated to the proposal; never stage/commit/push them. If a pre-existing modification overlaps a task file, stage only task hunks via explicit paths, or treat as hard blocker for that task if inseparable.
   - Verify the worktree destination under the autonomy contract.

   - Secret scan before every commit (see below).
6. For each pending task:
   - Announce which task is being worked on.
   - Make minimal code changes scoped to the task.
   - Run available project checks before committing (Gradle / npm / dataset gate as applicable to the repo).
   - Mark the checkbox in the tasks file: `- [ ]` → `- [x]`.
   - Checkpoint commit + push (next section).
   - Continue to the next task. **Do not stop between tasks.**
7. Fluid continuation: on a partially applied proposal, pick up remaining tasks, checkpoint-and-push each one, and leave prior commits untouched.

Guardrail: only mark `- [x]` when the task's behavior is fully implemented; never silently narrow or defer specified behavior.

## Checkpoint Commit + Push (inside the worktree)

After each completed task (or tightly-coupled task group), run this sequence. This replaces auto-commit "ask when in doubt" with "proceed when the gate passes".

### 1. Stage explicit paths only

```bash
git -C <worktree-path> add <explicit-file-paths-from-this-task>
```

- **Never** `git add -A` or `git add .`.
- Stage only files touched for this task, plus the tasks-artifact checkbox update.
- Never stage: `local.properties`, `.env*`, keystores, signing files, `node_modules/`, `dist/`, `build/`, `out/`, `.gradle/`, `.idea/workspace.xml`, or anything ignored by `.gitignore`.
- Checkbox updates in the tasks file ARE staged — they belong to the change.
- Always review the diff content before staging.

### 2. Verify staged diff + secret scan

```bash
git -C <worktree-path> diff --cached --check
git -C <worktree-path> diff --cached --stat
```

- `--check` failures (whitespace/conflict markers) must be fixed before committing.
- Scan the to-be-staged diff for secrets: API keys, tokens, passwords, private keys, connection strings, `.env` contents. If found in files not intended to hold them, that task is a hard blocker. Legitimate fixture/test credentials clearly marked as such in test fixtures are allowed.

### 3. Commit

```bash
git -C <worktree-path> commit -m "<type>: <lowercase imperative description>"
```

Conventional, lowercase imperative. Derive the type from the task:

- `feat: add reaction ingestion to orchestrator`
- `fix: handle monitor retry cancellation`
- `test: cover sync status failure`
- `docs: update openspec task notes`
- `refactor: simplify error handling`
- `chore: update dependencies`

Scope is optional: `feat(orchestrator): add reaction ingestion`.

### 4. Push immediately

Use the explicit push under the autonomy contract inside the worktree in normal mode only.

### 5. Push rejection handling

If push is rejected because the remote is ahead:

1. Run `git -C <worktree-path> pull --no-rebase origin <branch>` (merge, never rebase — history must not be rewritten).
2. If the merge auto-resolves cleanly: re-run affected checks, commit the merge, push again. Continue autonomously.
3. If conflicts require judgment: hard blocker — report exactly which files conflict and stop. **Never** `git push --force` or `--force-with-lease`.

### 6. Completion

After the last task (or when `instructions apply` reports `all_done`):

1. Ensure the worktree contains no unstaged task work (unrelated pre-existing files may remain untouched).
2. In normal mode verify the final push and run section 4, PR handoff. Include the PR URL.

3. Report:

```
## Worktree Autoship Complete

**Proposal:** <proposal>
**Worktree:** <worktree-path>
**Branch:** <branch> → origin/<branch>
**Progress:** N/N tasks complete ✓

### Shipped Checkpoints
- <hash> <type>: <message>
- <hash> <type>: <message>

### Left Untouched (pre-existing)
- <file>: <why>

Archive separately when ready.

```

## Pause Conditions (exhaustive)

Pause ONLY for:

- Failed safety, validation, branch, destination or PR handoff checks.

- Proposal selection genuinely ambiguous (ask once, then continue).
- Task unclear, implementation reveals a design issue, or a task needs work beyond the spec — same pause rules as `openspec-apply-change`.
- Secrets detected in a task's diff.
- Pre-existing worktree changes inseparably overlapping a task's files.
- Merge conflicts after a push rejection that cannot auto-resolve.
- openspec CLI reports `blocked` and the missing artifact is not part of this run.
- User interrupts.

A pause must always state: what blocked, what was already committed/pushed (with hashes), and the exact remaining tasks. **Anything not listed above is not a valid reason to pause.** In particular, never pause for commit permission, push permission, branch selection, or "is it a good time to push?"

## Hard Safety Rules

- Never mutate another active worktree
- Never switch branches in the original repo for task execution
- Never run task implementation, commits, or pushes outside `<worktree-path>`
- Never overwrite an existing folder
- Never delete unmerged work unless explicitly forced
- Never force-push, push tags, auto-rebase, auto-amend, squash, delete remote branches, or rewrite history (including via rebase during pull)
- Never stage unrelated or pre-existing changes; never stage secrets, credentials, or ignored build artifacts
- Never commit or push on a protected branch (`master`, `main`, `release/*`, `hotfix/*`, `prod/*`) or detached HEAD — this skill refuses those at creation
- Always run available quick checks (`build`, `test`, `lint`, dataset gate) before committing; on failure, fix forward if in task scope, otherwise pause as hard blocker
- Always push after each checkpoint commit (unless `--no-push` / `--dry-run`)
- Always report hashes and the final summary
- Treat `.gitignore` as ignore policy, not proof a file is safe to commit
