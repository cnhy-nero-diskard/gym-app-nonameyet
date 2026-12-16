# Tasks

Archived with an approved verification exception on 2026-12-16. [Issue #23](https://github.com/cnhy-nero-diskard/pawisdom/issues/23) tracks the three unchecked items (1.1, 1.2 and the Google discovery portion of 2.4) before external onboarding.

## 1. Verify prerequisites

- [ ] 1.1 **Deferred.** Test release Play Integrity on a second prepared project with the same signing identity. Record real-device results and resolve failures before rollout.
- [ ] 1.2 Document publisher OAuth client, consent review and project prerequisites in docs/release.md. **Deferred.** Check the steps against a test account without distributing private configuration.

## 2. Connect at runtime

- [x] 2.1 Add shared configuration parsing and a private connection record with phases and atomic replacement. Unit-test multiple clients, wrong package, malformed IDs, missing fields, interrupted saves, every phase transition and reload.
- [x] 2.2 Gate startup on saved configuration or setup and add file import. Initialize the default app once per process and bind services only after its options match the record. Widget-test cancellation, confirmation, retry and independent email sign-in. Run emulator navigation tests.
- [x] 2.3 Add Google authorization and paginated Management API discovery. Test denial, missing apps, successful getConfig, mismatched responses and token cleanup on all exits with fakes.
- [ ] 2.4 Update README setup steps and verify both paths reach sign-in on a prepared project without a shared backend. **File import passed. Google discovery verification deferred.**

## 3. Protect existing installations

- [x] 3.1 Route Firestore writes through a connection-generation writer and implement disconnect. Close writers, cancel timers, listeners and model work, then wait for pending writes. On timeout, keep the connection under a new generation and resume listeners and retries. Test delayed model responses, debounced previews and listener callbacks racing disconnect, including offline pending writes. Test a delayed result resolving after a timed-out disconnect, then a second disconnect, with no stale write or duplicate processing.
- [x] 3.2 Add a native process restart for every configuration change and resume interrupted cleanup from the disconnecting phase. On Android, test A→B→A, failed setup then a different project, repair then a different project, and process death at each cleanup step and phase write.
- [x] 3.3 Key rest timer, health import and other project-specific local state by project ID and UID. Test identical UIDs across projects including AI settings, after restart.
- [x] 3.4 Add the private migration bridge and the public migration gate. Add the private high-water mark and make tool/build_release.sh personal refuse codes at or below it. Document in docs/release.md how codes are allocated: bridge above every personal code, repair bridge above the installed public code, every public code above the mark. Also document the direct-install return from a repair bridge to public. Test equal and lower personal codes being refused, the return to public with data retained, an offline legacy draft carried through the bridge, process death at each migration step and phase write, a skipped bridge and a public upgrade over an offline or interrupted bridge reaching the gate with data unread and intact, recovery by a repair bridge without uninstalling, the same UID in a different project and explicit disconnect without reimport.
- [x] 3.5 Run the public build check and install a higher-code public APK over the private bridge on device. Confirm project continuity, journal access and no repeat Google prompt.

## Verification on 2026-12-16

- **1.1 deferred.** Only the owner project among the five accessible Firebase projects had the Android app registered. No second-project Play Integrity attestation was tested.
- **1.2 live OAuth checks deferred.** Reviewed the publisher and consent instructions in docs/release.md. Consent, revocation and denial still need verification with a non-owner OAuth test account.
- **2.4 file import passed.** Reviewed the setup paths in README.md. On a fresh Android API 37 emulator, signed public code 5 opened Google account sign-in. After cancellation, importing the owner project's google-services.json reached Pawisdom email sign-in and retained the project on restart.
- **2.4 Google discovery verification deferred.** Selecting a prepared test project through Google and reaching Pawisdom email sign-in still need verification with the test account.
- **3.5 passed.** After [PR #21](https://github.com/cnhy-nero-diskard/pawisdom/pull/21) reserved code 4, upgraded a 2406APNFAG running Android 16 in place from personal code 3 to private bridge 4 and then public 5. Both APK checks passed using case-sensitive extraction. The bridge confirmed sync and migration. The public build retained the pawisdom project and signed-in journal. All eight visible History entries matched their pre-upgrade hashes. Neither the first launch nor a second cold start prompted for Google access.
