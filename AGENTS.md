# Pawisdom agent instructions

For any request to merge a pull request, read and follow [the `merge-pr` skill](.agents/skills/merge-pr/SKILL.md) before merging, even if your client does not discover skills automatically. Green CI does not override incomplete OpenSpec verification, and a merge does not authorize a release: the skill's release mode runs only on an explicit release request.

For Gremlyn-format PR reviews, post the review to GitHub alongside the chat response without asking for separate confirmation. Consolidate findings into one inline review comment starting with `!RESOLVE`, followed by the Gremlyn heading, HEAD and priority counts, findings with locations, reproduction and required fixes, validation, and verdict. Use a plain review without the trigger when there are no findings.
