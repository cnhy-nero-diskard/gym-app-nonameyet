# Tasks

## 1. Discover stable releases

- [x] 1.1 Add a GitHub release reader and version comparison. Test paired assets, numeric ordering, drafts, prereleases, malformed responses, offline and rate limits with fixtures.
- [x] 1.2 Add the startup coordinator and Settings action outside the account gate. Test 24-hour boundaries, concurrent calls, manual overrides and private build exclusion with a fake clock.
- [x] 1.3 Present notes, Later and Skip. Widget-test persistence, manual rediscovery and deferral during workouts and unsaved edits. Document stable-only behavior in README.

## 2. Download and verify

- [x] 2.1 Implement consent, progress, cancellation and private file cleanup. Test redirects, interruptions, size limits and checksum errors without network access.
- [x] 2.2 Implement Android archive verification. Reject tampered signatures, wrong signers or packages, mismatched metadata and non-increasing codes in signed fixture tests.

## 3. Install through Android

- [ ] 3.1 Add scoped installer handoff and permission handling. Test denial, cancellation, return from settings, revalidation and a workout starting mid-download.
- [ ] 3.2 Document first installation and recovery in docs/release.md. Follow the instructions on a device with two signed builds and verify retained project settings, workout access and temporary file cleanup.
