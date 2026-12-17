# Tasks

## 1. Immutability in the protections check

- [x] 1.1 Make `tool/release.py protections` read `GET /immutable-releases` and fail when it reports `enabled: false`, answers `404`, or can't be read. Add `--workflow-token`, under which `401`, `403` and `404` print a `NOTE` instead, while `enabled: false` still fails. Serve the setting from the fake GitHub API, turned on by `protect()`. Verify with `flutter test test/release/protections_test.dart`: immutability on passes and prints its `ok` line; off fails in both modes; `401`, `403` and `404` fail by default and are noted with `--workflow-token`. Existing protections, release tag and dry-run tests still pass.
- [x] 1.2 Pass `--workflow-token` from the release workflow's "Check release protections" step. Verify with `flutter test test/release/workflow_test.dart`: a test requires the flag on that step. Also verify that `GITHUB_TOKEN="$(gh auth token)" python3 -I tool/release.py protections --tag v0.2.2` against the live repository prints `ok    published releases are immutable`, and that the same command with `--workflow-token` and no token prints the `NOTE` and passes. (`tool/release_tag.sh --dry-run` stops before protections while main's version, 0.2.1, is already tagged.)
- [x] 1.3 Update `docs/release.md`: immutability becomes a required setting, the standalone protections command passes `GITHUB_TOKEN="$(gh auth token)"`, and the workflow table explains the Eligibility `NOTE`. Verify that the documented command, run as written, passes against the live repository.

## Workflow follow-up

- Sync the delta into `openspec/specs/release-distribution/spec.md` and archive the change before merging, following the merge-pr skill.
