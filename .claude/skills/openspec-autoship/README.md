# OpenSpec Autoship Skill

Use the same workflow in Codex, Claude and OpenCode. Starting on clean,
current main creates a short-lived branch named for the change. Reuse a
suitable checked-out feature branch, including a worktree. Stop on collisions,
dirty main, protected destinations or unsafe upstreams.

## Usage

```
$openspec-autoship                # auto-select the active change
$openspec-autoship add-auth       # ship a named change
$openspec-autoship --dry-run      # full pass, no commit/push
$openspec-autoship --no-push      # commit checkpoints locally only
```

## Shipping

Push each verified checkpoint only to the matching branch on origin. After
the final push find the open PR from that branch into main, mark a draft
ready or create a ready PR if absent. Report the URL. On failure report the
branch and hash and retry only the lookup and handoff. Never merge or enable
auto-merge. Both local modes prohibit remote writes including PR updates.

## Safety Guarantees Retained

- Explicit-path staging only (never `git add -A` / `git add .`)
- Secret scan before every commit
- `git diff --cached --check` before every commit
- No force-push, no rebase, no amend, no history rewrite
- Pre-existing unrelated dirty files are never staged, committed, or pushed
- Quick project checks (build/test/lint) before each checkpoint

## Notes

- Archiving the change is intentionally left to the user
  (`$openspec-archive-change`) — only implementation and shipping are automated.
- If `git push` is rejected because the remote moved ahead, the skill merges
  (`git pull --no-rebase origin <branch>`) and continues; it stops only on real conflicts.
