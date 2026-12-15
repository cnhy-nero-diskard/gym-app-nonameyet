---
name: make-pr
description: Verify the current Pawisdom branch and open or reuse its GitHub pull request into main. Use when asked to make, create, or open a PR, not just to draft the PR description.
---

# Make PR

1. Require a clean worktree on the intended feature branch (not `main`, another protected branch, or a detached HEAD). Verify that `origin` fetch and push URLs point to the intended Pawisdom repository. Fetch `origin`, inspect `origin/main...HEAD`, and stop if there are no commits to propose or if unrelated changes would be published. Don't commit pending edits or rewrite the branch to prepare the PR.
2. Check for a matching open PR using `gh pr list --repo <owner/repo> --base main --head <branch> --state open --json url,headRefOid,headRepository`. Verify its head repository and return its URL rather than opening a duplicate. If it doesn't contain the local commits, report that fact and ask before publishing an update.
3. Run the checks in [the README](../../../README.md#run-the-required-checks) and `.github/workflows/ci.yml`. For app changes, run `flutter pub get`, `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `flutter test`, and `flutter build apk --debug`. Run the Firestore emulator check when rules or Firebase configuration change, and `npm ci` then `npm test` from `backend/` when that service changes. For a docs-only diff, check the diff and links instead. Record checks run and any gaps. Stop on failing checks or missing prerequisites for an applicable check.
4. Draft a title and body from the verified commits using `.github/pull_request_template.md`. Use `Closes #<number>` only for an issue fully addressed by the PR. List changes, verification results, and gaps. Don't add release notes or regenerate screenshots just to open a PR.
5. An explicit request to open the PR authorizes the normal push needed to create it; a request to preview or draft it does not. Before pushing, recheck the branch, checked SHA, clean worktree, and target. Reject mirror remotes and accept only an unset upstream or `origin/<branch>` matching the local branch. Push to the explicit feature ref with `git push --no-follow-tags -u origin HEAD:refs/heads/<branch>` (omit `-u` if already tracking). If rejected, stop; never force-push.
6. Use `gh pr create --repo <owner/repo> --base main --head <branch> --title <title> --body-file <file>` to open a ready-for-review PR. If creation fails after pushing, check for the same PR before retrying. Report the URL, head SHA, and verification results. Do not merge or enable auto-merge.
