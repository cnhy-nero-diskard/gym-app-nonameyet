# Design

## Context

`tool/release.py protections` runs twice per release:
- in the owner's preflight, from `tool/release_tag.sh`, with `gh auth token`;
- in the release workflow's Eligibility job, with the workflow token (`contents: read`, `actions: read`).

It checks the release environment and the tag rulesets, and it treats anything it can't read as missing. One thing the read-only API can't show, the ruleset bypass lists, is printed as a `NOTE` for the owner to verify in the UI.

`GET /repos/{owner}/{repo}/immutable-releases` reports the setting. GitHub documents that it needs admin read access and returns 404 when the setting is off. The live API returned `200 {"enabled": false}` to the owner before the setting was turned on, and `401` without a token. A workflow token can't be granted administration access.

## Goals / Non-Goals

**Goals:**
- Stop a release before tagging when immutability is off or can't be confirmed.
- Keep releases working from the workflow token, which can't read the setting.

**Non-Goals:**
- Checking the `immutable` field of a release after promotion. It detects a problem only once the release is public, and it can't be tested live before the next release.
- Making releases published before the setting immutable. GitHub doesn't apply it retroactively, and published releases are never edited.

## Decisions

1. **Read the setting in `protections`, alongside the environment and rulesets.**
   - `200` with `enabled: true` passes.
   - `200` with `enabled: false` fails as "off".
   - `404` fails as "off or unreadable", since GitHub uses it both for a disabled setting and for callers that can't see admin settings.
   - `401` or `403` fails as "can't be read".

   Alternatives:
   - A separate command: rejected. The script and the workflow already run `protections` as the gate.
   - Treating `404` as plainly "off": rejected. It would mislabel a token without access.

2. **Strict by default; the workflow opts out explicitly with `--workflow-token`.**
   - With the flag, an unreadable setting (`401`, `403`, `404`) prints `NOTE` that the owner's preflight checked it, instead of failing. A readable `enabled: false` still fails.
   - `tool/release_tag.sh` and local runs stay strict, so the preflight with the owner's access is the binding check.

   Alternatives:
   - Detecting `GITHUB_ACTIONS`: rejected. It is implicit, and any local shell with that variable would silently relax the check.
   - Failing closed in the workflow: rejected. The workflow token can never read the setting, so every release would stop.
   - An admin-capable token as a release secret: rejected. It would put a long-lived credential with repository admin access next to the signing key, a wider exposure than this check protects against.

3. **Output.**
   - Pass: `ok    published releases are immutable`.
   - Off: the failure names the setting's place, Settings → General → Releases.
   - Unreadable, strict: the failure says a token with admin access is needed, such as `gh auth token`.
   - Unreadable, workflow: the `NOTE` sits next to the existing ruleset-bypass `NOTE`.

4. **Tokens stay where they are.**
   - `release.py` doesn't call `gh` itself. `tool/release_tag.sh` already supplies `gh auth token` for api.github.com.
   - The runbook's standalone `protections` command passes `GITHUB_TOKEN="$(gh auth token)"`.
   - `check` and `next` still need no token for the public repository.

## Risks / Trade-offs

- [A tag pushed without `tool/release_tag.sh` skips the binding check, so the workflow only notes it.] → Only the owner can create release tags, and the runbook and the merge-pr skill release only through the script.
- [GitHub changes the endpoint's status codes.] → Only a `200` with `enabled: true` passes. Every other answer fails in strict mode. Workflow mode notes only `401`, `403` and `404`, and any other answer fails there too.
- [The workflow token gains read access one day.] → The workflow then enforces the setting too: a readable `enabled: false` fails in either mode.
- [Releases from before 2026-12-17, such as v0.2.1, stay mutable.] → They are protected by the immutable-tag ruleset and the never-edit policy, as before.

## Migration Plan

- The setting is already on. After merge, the next `tool/release_tag.sh` run prints the new `ok` line, and the Eligibility summary prints the `NOTE`.
- Rollback: revert the change. The setting itself can stay on.
