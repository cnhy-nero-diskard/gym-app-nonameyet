# Proposal

Source issue: [#2 Meet baseline release requirements](https://github.com/cnhy-nero-diskard/pawisdom/issues/2), scope item 5 ("Hosted model service"). The owner has superseded that item's hosted-model requirement: there is no hosted backend, Jev by TypeSafe AI is the primary model and Gemini 3.1 Flash-Lite through Firebase AI Logic is the fallback. Prerequisite change: `issue002-build-android-app-id-major` (archived as `2026-12-14-issue002-build-android-app-id-major`), because App Check and Firebase AI Logic attest the app under the application ID it settled.

## Why

AI-assisted interpretation and swap suggestions only work while the owner's Mac runs the Node backend and Ollama. A build on the owner's phone gets no annotations. This change gives the installed app its own model access, with no service to host. It also addresses the open question from the MVP: one of three benchmark reviews put "no lingering aches" in the during-exercise field.

## What Changes

- The app asks for AI decisions from the device itself. **Jev** (`jev-1.14.0`, TypeSafe's typed decision API) answers first. When the account has no Jev key, or Jev is unreachable, rate-limited, failing or returns an invalid answer, **Gemini 3.1 Flash-Lite** (`gemini-3.1-flash-lite`) answers the same questions through Firebase AI Logic (Gemini Developer API). When neither answers, the line stays retryable as it does today.
- The model chooses and never writes. Local code still parses names, weights, reps, units and set counts. It also splits the line's comment into verbatim phrases. The model only:
  - classifies each phrase as effort, during-exercise or after-exercise, with a yes/no check that it is an observation at all. Uncertain phrases stay in the comment unclassified.
  - picks one of the user's known exercise names when the local parser finds no name.
  - picks one swap option from the available, non-busy list. The app writes the reason itself.
- Lines with nothing to decide (no comment, name already found) no longer make a network call.
- Each AI-assisted annotation and swap records the model that produced it, and the preview shows it.
- Firebase App Check is activated in the app. Firebase enforces it for AI Logic from November 2026. Debug builds use the debug provider and release builds use Play Integrity.
- Each account supplies its own Jev API key on a new AI settings screen. The app checks the key with Jev, shows it masked, and stores it in that account's private Firestore settings. The user can replace or remove it.
  - Why not compile it into the app: release APKs will be built publicly on GitHub Actions for a planned in-app update feature. An embedded key would be readable by anyone who downloads the APK, and CI would have to hold it.
  - What this protects: TypeSafe documents only secret bearer keys and there is no backend, so the key is still on the phone when the app calls Jev. Keeping it out of the build limits it to the signed-in account.
  - Accounts without a key use the fallback.
- The app is self-service: the owner and anyone they allow use it for themselves, each with private data.
  - The Firebase project is chosen per build. The public APK uses `pawisdom`, so everyone who installs it keeps their notes in the owner's project, where the owner can see them. Someone who builds from source can use their own project.
  - On `pawisdom`, the fallback runs on the Spark plan under the Gemini API's unpaid-service terms. The owner accepts this while they are the only user. Billing must be linked before anyone else uses the project, because the unpaid terms forbid sending personal information and forbid offering the app in the EEA, Switzerland or the UK.
- Requests carry only the line, its phrases and the options being chosen from. Firebase AI Logic monitoring stays off.
- The app no longer uses `MODEL_ENDPOINT` or the Node backend. `backend/` stays in the repository, unused by the app, because CI's required **Backend** check runs it. Removing it is a follow-up that must also change branch protection and the `ci-workflow` spec.
- The device suite injects a fake decider instead of starting the loopback model fixture, so it still needs no secrets or live model.

## Capabilities

### New Capabilities
- `model-assistance`: how the app obtains AI-assisted decisions. Covers provider order and fallback, direct calls without a hosted service, how each account supplies and manages its Jev key, keeping keys out of builds and CI, App Check attestation, what data leaves the device, keeping deterministic values local, and recording which model answered.

### Modified Capabilities
- `workout-interpretation`: "Interpret exercise and session comments" now says observations are verbatim phrases from the note and that uncertain ones stay unclassified. A new requirement covers proposing a known exercise for a line with no name.
- `training-guidance`: "Suggest equipment-aware substitutions" now limits a suggestion to the listed available options and says what happens when none clearly fits.

## Impact

- Code:
  - `lib/model.dart` loses its HTTP endpoint.
  - `lib/swap.dart` uses the new swap decision, and `lib/account.dart` activates App Check.
  - New pure-Dart decision code goes in `lib/decisions.dart`, `lib/assist.dart` and `lib/jev.dart`, and `lib/gemini.dart` handles Firebase AI Logic.
  - The new `lib/ai_settings.dart` holds the key screen and key store, opened from the app bar in `lib/main.dart`.
  - Local phrase splitting goes in `lib/interpretation.dart`.
  - Call sites in `live_note.dart`, `import_notes.dart` and `history.dart` keep using `contextualize`.
- Data: a new `users/{uid}/settings/ai` document holds the account's Jev key. The existing owner-only rule for `users/{owner}/**` already covers it, so `firestore.rules` does not change.
- Dependencies: `firebase_ai` and `firebase_app_check`. No HTTP package; Jev is called with `dart:io`.
- Tests:
  - New unit tests cover phrase splitting, the Jev client and key check against a loopback server, Gemini request and response mapping, fallback order and decision mapping.
  - The new `integration_test/ai_settings_test.dart` covers saving, masking and removing a key.
  - `integration_test/pending_review_test.dart` injects a fake decider. `tool/device_model_fixture.mjs` is removed and `tool/test_device.sh` simplified.
  - `tool/check_owner_rules.mjs` gains an explicit cross-account case for `settings/ai`.
- Tooling: `tool/decision_benchmark.dart` replaces `backend/benchmark.mjs` for measuring the three representative notes against live Jev. It reads its key from a git-ignored `typesafe.local.json`, which the app itself never reads.
- Configuration: App Check needs a registered debug token for debug builds. Before a sideloaded release build can use the fallback, Play Integrity must be set up for apps distributed outside Google Play. That setup belongs with the release-build item of #2. A public release build needs only the Firebase client config (not secret) and the signing key.
- Docs: README "Model-assisted review" is rewritten and the device-check notes updated.
- CI: no workflow change. Flutter tests run with no key and no network beyond loopback. The Backend job keeps testing the unused backend until the follow-up removes it.
