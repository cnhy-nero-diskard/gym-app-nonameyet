# Tasks

## 1. Required checks

- [x] 1.1 Add a backend smoke test with bounded startup and cleanup. Run `npm ci` and `npm test` in backend and verify 404 for an unknown route and 401 for an unauthenticated interpretation request without live services.
- [x] 1.2 Create .github/workflows/ci.yml for PRs to main and pushes to main. Verify read-only contents permission, no persisted checkout credentials, no application secrets and no path exclusions.
- [x] 1.3 Add Flutter 3.50.1 stable with pub and Gradle caches. Document and run `flutter pub get`, `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `flutter test` and `flutter build apk --debug` from a clean checkout.
- [x] 1.4 Add the Firestore rules job with Node 22, JDK 21 and pinned firebase-tools. Confirm the README command `firebase emulators:exec --project demo-fitness-journal --only auth,firestore 'node tool/check_owner_rules.mjs'` passes.
- [x] 1.5 Add the Backend job and mirror the installation and test commands in README. Verify the job uses backend/package-lock.json and reports a nonzero test count.

## 2. Android coverage

- [ ] 2.1 Add an independent Android emulator workflow with nightly and manual triggers. Validate workflow syntax, schedule and boot readiness, and confirm it has no PR trigger.
- [ ] 2.2 Document the schedule, dispatch procedure and reason for separate execution. With demo emulators running, verify `flutter test integration_test --dart-define=USE_FIREBASE_EMULATORS=true` runs the full device suite.

## 3. Contributor workflow

- [x] 3.1 Align autoship and worktree instructions across .agents, .claude and .opencode, including the autoship README. Walk through clean main, an existing change branch, a protected destination and an unsafe upstream to verify only feature branches receive checkpoints.
- [x] 3.2 Specify ready-for-review PR creation, reuse and recovery in each skill. Verify a retry avoids duplicate PRs, no mode enables auto-merge, and dry-run and no-push perform no remote writes.
- [ ] 3.3 Add a short PR template and README branch instructions. Check that a contributor can identify the issue, describe changes, record tests and determine when manual merge is allowed.
- [ ] 3.4 Configure weekly Dependabot updates and validate ecosystem directories against pub at /, npm at /backend, Gradle at /android and GitHub Actions at /.

## 4. Live integration and enforcement

- [ ] 4.1 Open or reuse the implementation PR into main. Record the smoke test choice and integration schedule. Demonstrate a Flutter check failure with a temporary formatting violation, restore formatting in a follow-up commit and link both runs. Verify all three jobs pass on the final revision.
- [ ] 4.2 Use the observed GitHub Actions check names to activate a main ruleset. Read back the effective rules and verify a PR is required, zero approvals suffice, branches must be current, all three checks are required, deletion and force pushes are blocked, and there are no bypass actors. Record results in the PR and leave merge to the maintainer.

## Workflow follow-up

- After manual merge, confirm push CI passes on main, dispatch the Android workflow and verify the first scheduled run. Record any failures for follow-up.
