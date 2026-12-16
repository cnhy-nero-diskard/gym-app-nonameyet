# Tasks

## 1. Release eligibility

- [x] 1.1 Implement tag, ancestry, runtime support and version checks. Test annotated tags, off-main commits, outdated builds, prereleases, reused codes, codes equal to or below the private high-water mark, a missing mark and unavailable history with fixtures.
- [x] 1.2 Document version allocation against the private high-water mark, tag protections and owner approval in docs/release.md. Walk through the first release against the bridge code and a repair bridge code.

## 2. Isolated signing

- [x] 2.1 Add serialized release jobs with restricted permissions. Lint the workflow and verify PR and main checks retain read-only access without signing secrets.
- [x] 2.2 Configure temporary signing inputs and invoke tool/build_release.sh public. Test cleanup after failure and confirm the artifact allowlist contains only the checked pair and digest.
- [ ] 2.3 Add a public startup smoke test. Verify a fresh build reaches setup without owner configuration and a personal artifact fails the public gate.

## 3. Publication

- [ ] 3.1 Stage notes and verified assets in a draft. Test incomplete transfers, digest mismatch, tag movement, duplicate publication and successful stable promotion against a fake API.
- [ ] 3.2 Document protected environment setup and failed draft recovery. Dry-run the workflow without public publication and verify approval gates and final filenames.

## Verification on 2026-12-16

- **1.1** `flutter test test/release/check_test.dart`: 37 fixture tests pass. They cover lightweight and annotated tags, a moved tag, off-main commits, revisions before the runtime connection, eight prerelease and noncanonical tags, outdated versions, reused and lower codes, duplicate publication, codes equal to and below the mark on current main, a missing or unreadable mark, invalid build numbers, a shallow clone, a missing main or runtime revision, and an unreadable release history.
- **1.2** Walked docs/release.md through the real history in a scratch clone with `tool/release.py check`. The mark is now 5: bridge 4 and the public test build 5 installed on 2026-12-16. With no published release, `0.2.0+5` was refused at the mark and `0.2.1+6` was eligible. A tag before the runtime connection was refused. After publishing code 6 and raising the mark to 7 for a repair bridge, `0.2.2+7` was refused and `0.2.3+8` was eligible.
- **2.1** `flutter test test/release/workflow_test.dart`: 8 policy tests pass. ci.yml and android.yml keep `contents: read`, no job-level permissions, no environment and no `secrets.` or `github.token`. release.yml runs only on stable tag pushes in one `release` concurrency group without cancellation, grants nothing by default, gives write access only to publication and signing secrets only to the build step of the `release` environment job, removes signing inputs with `if: always()` before the artifact upload, pins every action to a commit SHA and keeps no checkout credentials. Mutating the workflow to leak a secret into publication and give the startup job write access failed two tests. shellcheck passed on all 19 run steps of the three workflows. The repository's default workflow token is read-only and it has no repository-level Actions secrets or variables. actionlint couldn't run in this session.
- **2.2** `flutter test test/release/sign_test.dart`: 16 tests pass against a stand-in build script. The build sees only `PAWISDOM_KEY_PROPERTIES`, pointing at a mode 700 folder under `RUNNER_TEMP` with mode 600 files and a relative `storeFile`. The folder is gone after success, a failed build, a mismatched APK version and a mismatched checksum. Missing or malformed secrets, an existing asset folder and invalid versions or codes stop before anything is written, and no output contains a secret. The asset folder holds only `pawisdom-0.2.0+6-public.apk` and its `.sha256`, and the outputs carry the matching digest. A real run with a throwaway key produced and checked the signed APK, removed the signing folder and Gradle daemon, and handed on only the pair and digest. An earlier real run failed at the public gate and also removed its signing inputs. That failure came from `unzip` on macOS: R8 names `res/9n.9.png` and `res/9N.9.png`, which collide on a case-insensitive file system. `tool/check_apk.sh` now extracts each entry into its own folder.
