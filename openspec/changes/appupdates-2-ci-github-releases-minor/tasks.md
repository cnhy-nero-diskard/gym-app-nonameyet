# Tasks

## 1. Release eligibility

- [ ] 1.1 Implement tag, ancestry, runtime support and version checks. Test annotated tags, off-main commits, outdated builds, prereleases, reused codes, codes equal to or below the private high-water mark, a missing mark and unavailable history with fixtures.
- [ ] 1.2 Document version allocation against the private high-water mark, tag protections and owner approval in docs/release.md. Walk through the first release against the bridge code and a repair bridge code.

## 2. Isolated signing

- [ ] 2.1 Add serialized release jobs with restricted permissions. Lint the workflow and verify PR and main checks retain read-only access without signing secrets.
- [ ] 2.2 Configure temporary signing inputs and invoke tool/build_release.sh public. Test cleanup after failure and confirm the artifact allowlist contains only the checked pair and digest.
- [ ] 2.3 Add a public startup smoke test. Verify a fresh build reaches setup without owner configuration and a personal artifact fails the public gate.

## 3. Publication

- [ ] 3.1 Stage notes and verified assets in a draft. Test incomplete transfers, digest mismatch, tag movement, duplicate publication and successful stable promotion against a fake API.
- [ ] 3.2 Document protected environment setup and failed draft recovery. Dry-run the workflow without public publication and verify approval gates and final filenames.
