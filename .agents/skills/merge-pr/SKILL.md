---
name: merge-pr
description: Verify and merge a Pawisdom GitHub pull request into main. Use whenever asked to merge a PR, including "merge PR 20" or "merge, no release". Check OpenSpec implementation and verification before merging, even when CI is green.
license: MIT
compatibility: Requires Git, authenticated GitHub CLI, and OpenSpec for associated changes.
---

# Merge PR

Adapted from Backlogium's `merge-pr` skill. A merge does not authorize a release.

## 1. Identify the PR and read its scope

- Verify `origin` points to the intended Pawisdom repository. Use the PR number or URL the user gave; otherwise list open PRs targeting `main` and ask which one to merge. Never auto-select.
- Read the PR body, changed paths, state, draft status, base, head SHA, and reviews. Only merge an open, non-draft PR targeting `main`. Report conflicts or blocking reviews instead of bypassing them.
- Match OpenSpec changes by the PR body, changed `openspec/changes/` paths, or head branch name (strip a leading `type/` if present). Look under `openspec/changes/archive/` too. Inspect the files at the PR head, not a possibly stale local branch. If no change is associated, say so and confirm before merging. If the association is ambiguous, ask which changes apply.

## 2. Gate on implementation and verification

- For each associated change, read `tasks.md` and the PR's verification notes. `openspec status --change <name> --json` checks planning artifacts; `isComplete: true` does **not** prove that implementation or verification is done. For active changes use `openspec instructions apply --change <name> --json` to cross-check task progress. Review archived checklists too.
- If tasks are unchecked, completion evidence is missing, or the PR calls out outstanding verification, report the exact tasks or gaps and ask whether to stop or merge as an explicit exception. Do not sync, archive, push, or merge while waiting. A bare merge request, green CI, and "no release" are not exceptions. If the user explicitly accepts the identified gaps, leave unfinished tasks open and the change unarchived.
- For a complete active change, sync delta specs using [`openspec-sync-specs`](../openspec-sync-specs/SKILL.md), then archive using [`openspec-archive-change`](../openspec-archive-change/SKILL.md). If the client cannot load those skills by name, read the linked files. Skip sync if there are no deltas. If already archived and synced, don't edit anything. An explicit request not to archive skips the sync/archive step, not the verification gate.
- Before any sync/archive edits, use a clean worktree for the PR head branch. Fetch and fast-forward only; verify the local SHA matches the inspected PR head. Stop if the branch diverged, is not writable, or the head changed. Commit and push sync and archive separately to the verified PR branch, without tags or force. Re-read the PR and recheck the new head after those pushes.

## 3. Merge the verified head

- Review `gh pr checks <number>` and confirm the current head has passing `Flutter`, `Firestore rules`, and `Backend` CI jobs, plus any other required checks. Stop if any required check is missing, pending, or failing. Do not enable auto-merge or bypass branch protection.
- Reconfirm the PR is open, ready, and targeting `main`. Merge using the verified head SHA:

  ```bash
  gh pr merge <number> --merge --match-head-commit <verified-head-sha>
  ```

  Use squash or rebase only if requested. Do not delete branches. If GitHub rejects the merge, report the blocker rather than retrying with weaker checks.
- Verify GitHub reports `MERGED`. Report the merge SHA, what was synced or archived, and any explicitly accepted gaps. Do not build a release, bump a version, push a tag, or publish a release as part of a merge. Handle an explicit release request separately using [the release guide](../../../docs/release.md).
