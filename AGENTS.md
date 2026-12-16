# Pawisdom agent instructions

For any request to merge a pull request, read and follow [the `merge-pr` skill](.agents/skills/merge-pr/SKILL.md) before merging, even if your client does not discover skills automatically. Green CI does not override incomplete OpenSpec verification, and a merge does not authorize a release: the skill's release mode runs only on an explicit release request.
