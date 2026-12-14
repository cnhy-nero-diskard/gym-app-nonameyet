# Tasks

## 1. Dependencies and local configuration

- [x] 1.1 Add `firebase_ai: ^5.2.0` and `firebase_app_check: ^0.5.2` with `flutter pub add`, and verify that `flutter pub get` succeeds, `pubspec.lock` lists both, and `flutter build apk --debug` still builds (the Android min SDK must be at least 24)
- [x] 1.2 Add `typesafe.local.json`, the benchmark's key file, under the local-config entry in `.gitignore`. The app never reads it. Verify with `git check-ignore typesafe.local.json`

## 2. Local phrase splitting

- [x] 2.1 Add `observationPhrases` to `lib/interpretation.dart`. It strips surrounding brackets, splits on `,` `;`, a sentence-ending `.` and `but` / `though` / `although` / `then`, keeps `and` and decimals intact, and returns at most 6 phrases of at most 160 characters. Verify with a new `test/observations_test.dart` that covers `(painful but no lingering aches)`, `(easy)`, `(nowhere close to 1 rep with 20kg)`, `heavy and slow`, `2.5kg jump, felt fine`, an empty comment and the limits

## 3. Decision contract and Jev client

- [x] 3.1 Add `lib/decisions.dart` (pure Dart) with `ChoiceQuestion`, `YesNoQuestion`, `DecisionRequest`, `Decision` (answers plus `model`), `Decider`, answer validation, `FallbackDecider` and `DecisionUnavailable`. Verify with `test/decisions_test.dart` that:
  - a valid primary answer skips the fallback
  - a primary with no key, or one that fails, uses the fallback
  - an answer with a missing question, an unknown option or a probability outside 0–1 uses the fallback
  - two failures raise `DecisionUnavailable`
- [x] 3.2 Add `lib/jev.dart` with `JevDecider`:
  - It sends `POST /v1/systemone` pinned to `jev-1.14.0`, with a bearer key from an injected key source.
  - It has a 5 s per-attempt timeout and a 10 s budget, and retries 408, 429 and 5xx, connection errors and timeouts, with backoff and `retry-after-ms` / `Retry-After`.
  - It refuses `http` except on loopback.
  - Its key check (`GET /v1/models`) returns accepted for 200, rejected for 401 or 403, and unchecked for anything else.

  Verify with `test/jev_test.dart` against a loopback `HttpServer`:
  - the request body and header
  - choice and noul parsing, and the echoed `model`
  - a 429 followed by 200 honoring `retry-after-ms`
  - a 401 with no retry
  - an exhausted budget
  - a malformed body
  - a missing key that fails without connecting
  - the three key-check results

## 4. Per-account Jev key

- [x] 4.1 Add the key store to the new `lib/ai_settings.dart`:
  - read, save and remove `typesafeApiKey` in `users/{uid}/settings/ai`, reading from the cache first and the server on a miss
  - a key source that reads only the signed-in UID's document and returns nothing when no one is signed in
  - a `maskKey` helper that shows only the last four characters

  Verify with `test/ai_settings_test.dart` (key source with injected UID and reader functions, plus masking of normal and short keys)
- [x] 4.2 Add the AI settings screen in `lib/ai_settings.dart`, opened from an app bar action in `lib/main.dart`. It has:
  - an obscured field
  - a Jev check before saving, with accepted, rejected and unchecked messages
  - the masked saved key, with replace and remove
  - a note that lines with comments go to Jev, or to Gemini when Jev is unavailable

  Verify with a new `integration_test/ai_settings_test.dart` on the emulators, with an injected key check, that covers these spec scenarios:
  - "Save a working key": the key is saved and masked
  - "Rejected key": a rejected key is not saved
  - "Jev unreachable while saving": an unchecked key is saved with its message
  - "Remove the key": removal clears it
  - "Another account on the same device": a second account sees no key
- [x] 4.3 Add a cross-account read and write case for `users/{uid}/settings/ai` to `tool/check_owner_rules.mjs`, and verify that `firebase emulators:exec --project demo-fitness-journal --only auth,firestore 'node tool/check_owner_rules.mjs'` passes

## 5. Gemini fallback and App Check

- [x] 5.1 Add `lib/gemini.dart` with `GeminiDecider` on `FirebaseAI.googleAI()`:
  - model `gemini-3.1-flash-lite`
  - a JSON `responseSchema`: an enum string per choice and a boolean per yes/no, all required
  - `ThinkingLevel.minimal` and a small `maxOutputTokens`
  - a system instruction that treats the note as data
  - an injectable generate function

  Verify with `test/gemini_test.dart`:
  - the schema properties and enums
  - the prompt holds only the state and questions
  - valid JSON maps to a `Decision` with model `gemini-3.1-flash-lite`, a null confidence and 1/0 probabilities
  - invalid JSON, an unknown enum value or a generator error throws
- [x] 5.2 Activate App Check in `connectFirebase` (`lib/account.dart`) for a real project only: `AndroidPlayIntegrityProvider()` in release builds, and `AndroidDebugProvider(debugToken:)` with an optional `APP_CHECK_DEBUG_TOKEN` define otherwise. Skip it in emulator mode. Verify that `flutter analyze` is clean and the emulator branch is unchanged (`git diff` shows App Check only in the real-project branch)

## 6. Interpretation and swap decisions

- [x] 6.1 Add `lib/assist.dart` (pure Dart). It builds a line's request:
  - per phrase, a companion noul and an effort / during / after choice
  - when the local name is missing, a companion noul and a choice of known names (from alias targets and gym moves)

  It maps a `Decision` into `{exercise, effort, during, after, model}` with thresholds of noul ≥ 0.7, and confidence ≥ 0.5 when present. Verify with `test/assist_test.dart`:
  - `painful` goes to during and `no lingering aches` to after
  - a low-confidence phrase stays unclassified
  - an exercise is proposed only from the known list and only when the local name is missing
  - the sets are identical before and after mapping
  - a line with nothing to decide builds no request
  - the request contains only the line, its phrases and the options (no rules, UID, key or other lines)
- [x] 6.2 Rewrite `lib/model.dart`:
  - remove `askModel` and `MODEL_ENDPOINT`
  - add a replaceable `decider`: Jev with the signed-in account's key source and the Gemini fallback, or Jev only in emulator mode
  - route `contextualize` through `lib/assist.dart`. When a request is needed and fails, `DecisionUnavailable` is raised so callers set `retry`. With no request, it returns `suggested`
  - make `previewText` append `via <model>`

  Verify that `test/model_revision_test.dart` still passes and that a new `test/model_test.dart` with a fake decider covers the suggested result with its model, the no-request path and the propagated failure
- [x] 6.3 Add the swap request and mapping to `lib/assist.dart`: a companion `fits` noul plus a `replacement` choice over option IDs, and a reason built on the device. Add `suggestSubstitute` to `lib/model.dart`. In `lib/swap.dart`, use it, record `suggestedBy` on the chosen item, and keep "No matching substitute found." and "Unable to suggest a substitute…" for no fit and for failure. Verify with new cases in `test/swap_test.dart`: an accepted candidate carries its reason and model, low fit gives no candidate, and an ID that wasn't offered is rejected

## 7. Device suite and documentation

- [x] 7.1 Make `integration_test/pending_review_test.dart` inject a fake decider. Delete `tool/device_model_fixture.mjs`, and reduce `tool/test_device.sh` to running the suite. Verify with `bash -n tool/test_device.sh`, `flutter analyze` (integration tests included) and `git grep -n "device_model_fixture\|8787" -- tool integration_test` returning nothing
- [x] 7.2 Rewrite the README's "Model-assisted review" section to cover:
  - Jev as primary with the pinned model, and Gemini 3.1 Flash-Lite as the fallback, with the reason for the choice
  - each account pasting its own key in AI settings, and no key in any build (a public CI release passes only the Firebase client config and the signing key)
  - `typesafe.local.json` as the benchmark's key file only
  - the run command with just the Firebase define file
  - registering an App Check debug token and the optional `APP_CHECK_DEBUG_TOKEN`
  - leaving AI monitoring off, and the Spark unpaid terms
  - `pawisdom` is owner-only. Anyone else uses their own Firebase project, built from source with their own config until the app can connect at runtime, so their notes, Gemini quota and terms are their own.
  - what leaves the device
  - `backend/` as legacy

  Also update the device-check paragraph that mentions the port-8787 fixture. Verify that `git grep -n "MODEL_ENDPOINT\|OLLAMA" README.md` finds only the legacy note

## 8. Live benchmark

- [x] 8.1 Add `tool/decision_benchmark.dart`. It reads `TYPESAFE_API_KEY` from `typesafe.local.json` and runs the three representative notes through `lib/assist.dart` and `JevDecider`. It prints latency, accepted context, the answering model and input tokens, and exits with a clear message when the key is missing. Verify that `dart analyze tool/decision_benchmark.dart` is clean and a run without the key prints that message
- [ ] 8.2 With the owner's key in `typesafe.local.json`, run `dart run tool/decision_benchmark.dart` and record the latencies, the classification of the three notes, the input tokens and the estimated cost in the README in place of the Ollama figures. Verify that the README states the numbers and the date measured

## 9. Integration checks

- [ ] 9.1 Run the required checks: `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `flutter test`, `flutter build apk --debug`, the Firestore rules check and `cd backend && npm test`. Also verify that `git grep -n "TYPESAFE_API_KEY\|typesafe.local" -- lib` finds nothing (spec: "Release build made in CI")
- [ ] 9.2 On a device or emulator, run with `--dart-define-from-file=firebase-client.local.json` and a registered App Check debug token. Save a working key in AI settings, then enter `Cable lateral raise 5kg 10rps (painful but no lingering aches)`. Verify that the preview shows `during · painful`, `after · no lingering aches` and `via jev-1.14.0` (spec: "Save a working key", "Jev answers a line")
- [ ] 9.3 Remove the key in AI settings and enter the same line. Verify that the preview shows the same classification `via gemini-3.1-flash-lite` (spec: "Remove the key", "Account without a Jev key", "The fallback answers a line")
- [ ] 9.4 In airplane mode, enter `Bench press 10kg 12x12rps` and `Bench press 10kg 12x12rps (easy)`. Verify that the first completes without a retry and the second offers "Retry interpretation" and completes after reconnecting (spec: "Plain line while offline", "Both models are unreachable")
- [ ] 9.5 Mark a station busy in a routine with a gym list and ask for a substitute. Verify that a listed exercise appears with a reason, and that accepting it updates the planned item (spec: "Replace a movement with an occupied station")

## Workflow follow-up

- Record the model choice and its reason in the PR description, as the issue's acceptance criteria ask.
- Propose removing `backend/` together with the CI Backend job, the branch-protection check and the `ci-workflow` spec.
- Under the release-build item of #2:
  - Set up Play Integrity for an app distributed outside Google Play before App Check unenforcement ends on 2027-01-21, then confirm the fallback from a release build.
  - Keep the public GitHub Actions release free of secrets other than the signing key.
- Turn off new sign-ups in `pawisdom`'s Firebase Authentication, so a public APK can't create accounts there.
- Propose a follow-up change that lets the app connect to the user's own Firebase project at runtime (Backlogium's endpoint-and-token pattern), so public release APKs carry no Firebase config.
- Archive the change once the PR is merged, so `model-assistance`, `workout-interpretation` and `training-guidance` are synced into `openspec/specs/`.
