---
name: autocmt
description: Make guarded Git checkpoint commits on a Pawisdom feature branch, with optional explicit push. Use when the user invokes autocmt on, off, status, or checkpoint, or explicitly asks for automatic checkpoint commits outside OpenSpec autoship.
---

# Auto-commit checkpoints

| Mode | Behavior |
| --- | --- |
| `on` | Enable local checkpoints after each completed, verified unit of work for this session and current worktree and branch. |
| `off` | End automatic checkpoints without committing or pushing. |
| `status` | Report mode, branch, and pending changes without staging, committing, or pushing. |
| `checkpoint` | Commit the current authorized work once, without changing the mode. |
| `checkpoint --push` | Make that checkpoint and explicitly opt in to publishing the verified outgoing commits once. |

Default to off in a new session. Don't persist the setting or carry it to another branch or worktree. Let `openspec-autoship` manage its own checkpoints when it is running.

## Checkpoint workflow

1. Identify the repository, worktree, current branch, status, and index. Stop on detached HEAD, protected branches (including `main`, `master`, `release/*`, `hotfix/*`, and `prod/*`), or a merge, rebase, or other Git operation in progress. If no in-scope edits remain, report that and stop.
2. Inspect staged and unstaged diffs and intended untracked files. Commit only completed work authorized by the user, not every dirty file. Leave pre-existing staged work untouched; stop if it would be included. For mixed files, stage only clearly separable task hunks or stop if they can't be isolated. Exclude credentials, ignored local configuration, signing files, and build output.
3. Run checks appropriate to the work (see [the README](../../../README.md#run-the-required-checks)); stop on failures. Stage exact paths or task hunks, review `git diff --cached` and `git diff --cached --check`, and commit coherent units with a short imperative message such as `fix: preserve workout note drafts`. Never create an empty commit, amend, or rewrite history.
4. Push only when explicitly authorized for this checkpoint. Recheck the worktree and branch, verify `origin` fetch and push URLs and that the upstream is unset or matches `origin/<branch>`, and inspect all outgoing commits for scope. Use a normal push to the explicit feature ref without tags. Stop on a missing, mismatched, or mirrored destination, unrelated outgoing commits, or a rejected push. Never force-push.
5. Report commit SHAs and subjects, verification, skipped edits, and whether the checkpoint was pushed.
