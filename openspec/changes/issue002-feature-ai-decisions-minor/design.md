# Design

## Context

Today `askModel` in `lib/model.dart` posts to `MODEL_ENDPOINT` with the user's Firebase ID token. `backend/server.mjs` verifies the token and calls Ollama. It has two routes:

- `interpret` returns `{exercise, effort, during, after}` strings of at most 160 characters. The server blanks any phrase that is not verbatim in the note.
- `substitute` returns one option ID from the list it was given, plus a free-text reason.

`contextualize` is the only entry point for line interpretation. It is used by `live_note.dart` (drafts and finished sessions with `awaitingModel`), `import_notes.dart` and `history.dart`. Lines move `pending` → `suggested` or `retry`, and `acceptsModel` discards late results after an edit, a scope change, a rule change or a review. The Android device suite stands up `tool/device_model_fixture.mjs` on port 8787 in place of the backend.

The Firebase project is fixed per build. `connectFirebase` reads `FIREBASE_PROJECT_ID`, `FIREBASE_APP_ID`, `FIREBASE_API_KEY` and `FIREBASE_SENDER_ID` from Dart defines. There is no `google-services.json` and no way to switch projects at runtime. `firestore.rules` gives each account read and write access to `users/{uid}/**` only.

Constraints that shape the approach (motivation is in proposal.md):

- **Owner decisions.** No hosted backend or Cloud Run. Jev is primary and Gemini 3.1 Flash-Lite through Firebase AI Logic is the fallback. AI monitoring stays off. Firebase Auth stays in Flutter. Numeric parsing stays local.
  - Each account supplies its own Jev key in the app, because release APKs will be built publicly on GitHub Actions for a planned in-app update feature.
  - The app is self-service: the owner and anyone they allow use it for themselves.
  - `pawisdom` stays on Spark while the owner is its only user, so the Gemini Developer API unpaid terms apply.
- **Jev** (docs.typesafe.ai, read 2026-12-14):
  - `POST https://api.typesafe.ai/v1/systemone` with `Authorization: Bearer <key>`. The body is `{model, state, questions}`.
  - Question types: `choice` (1–255 named options; returns `choice`, `confidence` and `probabilities`) and `noul` (returns the probability of yes).
  - The response echoes the versioned `model` that answered.
  - Only static bearer keys are documented. There are no scoped keys, spend caps or client-side guidance, and the JS SDK calls browser use `dangerouslyAllowBrowser`.
  - Typical latency is about 100 ms. Rate limits are per organization. Pricing is $0.042 per million input tokens, and output is free.
  - Documented weak spots: generation, numbers, dates, first-option bias, and text in the state that argues for an answer. For "none fits" cases the docs recommend a companion yes/no question rather than an "other" option.
  - SDK retry defaults: 408, 429 and 5xx, 2 retries, 500 ms backoff capped at 5 s with 25 % jitter, honoring `Retry-After` and `retry-after-ms`.
- **Firebase AI Logic** (`firebase_ai` 5.2.0, `firebase_app_check` 0.5.2, read from the package sources):
  - `FirebaseAI.googleAI()` picks up the app's App Check and Auth instances.
  - `generativeModel` takes `generationConfig` (`responseMimeType`, `responseSchema`, `thinkingConfig`, `maxOutputTokens`) and `systemInstruction`.
  - Failures throw `FirebaseAIException` subclasses or `FirebaseAISdkException`.
  - Firebase began enforcing App Check for AI Logic on 2026-11-02. It can be unenforced only until 2027-01-21.
  - `activate` takes `providerAndroid: AndroidDebugProvider(debugToken: …)` or `AndroidPlayIntegrityProvider()`.
  - Monitoring is a console setting only. The per-user quota is 100 requests per minute.

## Goals / Non-Goals

**Goals:**
- One decision contract that both models answer, so the fallback is a drop-in and tests need no network.
- Every option a model can pick is produced on the device, so a model can't invent a phrase, an exercise or a swap target.
- Keep the stored annotation shape, so existing sessions and the `acceptsModel` guard keep working unchanged.
- Put no secret in any build artifact, so CI can build public releases.

**Non-Goals:**
- Removing `backend/`, its CI job or the branch-protection check (follow-up).
- Release signing, Play Console linking and the Play Integrity "outside Google Play" setup. These belong to the release-build item of #2.
- Remote Config model switching, threshold tuning beyond the starting values, and App Check enforcement for Firestore or Auth.

## Decisions

### Ask typed questions about options the device supplies
Local code builds every question. The models only pick.

| Decision | Questions sent | Accepted when |
|---|---|---|
| Comment phrase *i* | noul `observation_i`: does the phrase report effort, a sensation during the exercise, or how the user felt afterwards? choice `kind_i`: `effort` \| `during` \| `after` | noul ≥ 0.7, and choice confidence ≥ 0.5 when the model reports one |
| Missing exercise name | noul `names_exercise`: does the line identify one of the listed exercises? choice `exercise` over known names | same thresholds |
| Swap | noul `fits`: does any listed option train the same movement or muscle group? choice `replacement` over option IDs, each described as `<exercise> on <station> (movement: …)` | same thresholds |

All questions for one line go in a single request, because Jev evaluates them in parallel against one state. The state is `{"note_line": <text>}` for lines and `{"planned_exercise", "movement"}` for swaps. Phrases and names appear in the question text itself, because Jev handles indirection poorly. Accepted phrases fill `effort`, `during` and `after`, joined with `; ` and capped at 160 characters. Rejected phrases simply stay in `comment`, which always holds the full original text.

Alternatives considered:
- An `other` option instead of the companion question. The docs say it competes for probability with the real options.
- Gemini-style free-text extraction with Jev as a checker. That inverts the owner's primary and fallback roles and brings hallucination back.

The thresholds are named constants in one place. They are the docs' starting values and will be tuned with the benchmark.

### Split comments into phrases on the device
`observationPhrases(comment)` lives in `lib/interpretation.dart`. It:

1. strips surrounding brackets
2. splits on `,`, `;`, sentence-ending `.` (not decimals), and the words `but`, `though`, `although` and `then`
3. trims each part and drops empty ones
4. keeps up to 6 phrases of at most 160 characters each

It does not split on `and`, so "heavy and slow" stays one phrase. "painful but no lingering aches" gives `painful` and `no lingering aches`, which is the case the Ollama benchmark got wrong.

### One contract, two adapters, one fallback wrapper
- `lib/decisions.dart` (pure Dart) holds the contract: `ChoiceQuestion` and `YesNoQuestion`, `DecisionRequest`, and `Decision`. A `Decision` holds the answers plus the `model` that produced them. `ChoiceAnswer` has a nullable confidence; `YesNoAnswer` has a probability. The file also defines `Decider`, `FallbackDecider(primary, fallback)` and `DecisionUnavailable`.
- `lib/assist.dart` (pure Dart) builds the requests above from a line, its local annotation, rules and equipment, or from a swap. It also maps a `Decision` back into annotation context or a swap candidate. Pure Dart lets unit tests and the benchmark script use it without Flutter.
- `lib/jev.dart` is `JevDecider`. It calls the API over HTTPS with `dart:io` `HttpClient`, as `model.dart` already does, because TypeSafe ships no Dart SDK. It asks a key source for the current account's key on every request. It also provides the key check used by the settings screen (see below). The base URI is injectable, and only loopback may use `http`, for tests.
- `lib/gemini.dart` is `GeminiDecider` on `firebase_ai`:
  - model `gemini-3.1-flash-lite` on `FirebaseAI.googleAI()`
  - `responseMimeType: application/json` and a `responseSchema` object with one property per question: `Schema.enumString` for choices, `Schema.boolean` for yes/no
  - `ThinkingLevel.minimal` and a small `maxOutputTokens`
  - a system instruction that treats the note as data

  It takes an injectable generate function, so the request and response mapping is unit-tested without Firebase.
- `lib/model.dart` keeps `contextualize`, `acceptsModel`, `updateFinishedAnnotation` and `previewText`, and adds `suggestSubstitute`. It owns a replaceable `decider`. By default this is Jev, using the signed-in account's key, with the Gemini fallback. It is Jev alone in emulator mode, and a fake in tests.

### Fall back on failure only
`FallbackDecider` calls Gemini when Jev:

- has no key for the signed-in account
- throws after its retry budget
- returns a non-retryable error (400, 401, 403, 404, 413, 415, 422)
- returns an answer that fails validation: a missing question, a wrong type, an option that wasn't offered, or a probability outside 0–1

A low-confidence answer is a valid answer, and the user reviews it. A second opinion would also send more note text to the unpaid tier.

When both fail, `DecisionUnavailable` reaches the existing `catch`, which sets the line to `retry`. In the swap dialog it produces the existing "Unable to suggest a substitute" message.

### Jev client policy
- Pin `jev-1.14.0`. The aliases `jev-latest` and `jev-preview` move on new releases, which would change answers silently.
- Use a per-attempt timeout of 5 s and a total budget of 10 s.
- Retry 408, 429 and 5xx (529 included), connection errors and timeouts. Allow 2 retries with 500 ms × 2ⁿ backoff, capped at 5 s, with up to 25 % jitter. Honor `retry-after-ms` and `Retry-After` in seconds only while the total budget allows, otherwise fall back.
- The interactive budget is tighter than the SDK defaults, because the fallback is a better use of the time than a 60 s wait.

### Per-account key, stored with the account's private data
- The signed-in user opens a new AI settings screen (`lib/ai_settings.dart`) from the app bar and pastes their key into an obscured field.
- On save, the app sends Jev a `GET /v1/models` request with the key:
  - 200: the key is saved.
  - 401 or 403: the app says the key was rejected and saves nothing.
  - Any other failure (offline, timeout, 429, 5xx): the key is saved and the app says it couldn't be checked.
- The key is stored as `typesafeApiKey` in `users/{uid}/settings/ai`, next to the existing `settings/rules` and `settings/gym`. The existing `users/{owner}/**` rule already makes it owner-only, so `firestore.rules` does not change. `tool/check_owner_rules.mjs` gains an explicit cross-account case for this document.
- The default key source reads the signed-in account's document, from the Firestore cache first and the server only on a miss. It therefore works offline, costs no billed read after the first, and a replaced or removed key takes effect on the next decision. It only ever reads the current UID's document, so a second account on the same device never sees the first account's key.
- The screen shows only the last four characters. It explains that lines with comments go to Jev, or to Gemini when Jev is unavailable. The key is sent only to Jev, in the `Authorization` header, and never appears in a request body or in a Gemini prompt.
- Why not compile it in: release APKs will be built publicly on GitHub Actions for a planned in-app update feature. A `--dart-define` string is readable in any downloaded APK, and CI would have to hold the key as a secret.
- Alternatives considered:
  - A shared key in an allowlisted config document behind a custom claim. It needs a rules change and an admin script, and allowed users could still read the key on their phones, so it is no stronger.
  - Cloud Functions. That is a hosted backend, which is excluded, and it needs Blaze.
  - Obfuscating an embedded key. That only slows extraction down.
- `typesafe.local.json` remains only as the developer benchmark's key file. It is git-ignored, and the app never reads it.

### App Check attestation
- `connectFirebase` activates App Check right after `Firebase.initializeApp` for a real project:
  - release builds use `AndroidPlayIntegrityProvider()`
  - other builds use `AndroidDebugProvider(debugToken:)` with an optional `APP_CHECK_DEBUG_TOKEN` define, so one registered token survives reinstalls. When the define is empty, the SDK logs a fresh token to register.
- The debug token define is for local debug builds only. Release builds never read it, so a public CI release passes no secret defines, only the Firebase client config (not secret) and the signing key.
- Emulator mode skips App Check and the Gemini fallback, because the demo project can't reach AI Logic.
- Limited-use tokens are left off. Replay protection adds a Play Integrity call per request for no gain at this scale.

### Data leaving the device
A request carries only the line text (or the planned exercise and movement), the phrases, and the option names and descriptions. It never carries the UID, email, rules, other lines or history. Monitoring stays off. No client API turns it on, and the README says to leave the console setting alone.

### One Firebase project per build
- The project a build is made with is the project every install of it uses. This change keeps that model.
- **Public APK.** The CI release passes `pawisdom`'s client config, so everyone who installs it signs up in `pawisdom`.
  - The rules keep accounts out of each other's data, but not out of the project owner's view: the owner can read every account's notes and key in the console.
  - Accounts without a Jev key use the Gemini fallback on `pawisdom`'s Spark quota and unpaid terms.
  - The owner accepts those terms while they are the only user. Before anyone else uses `pawisdom`, billing must be linked, which moves the fallback to paid terms with no code change. The unpaid terms forbid sending personal information and allow only paid services for apps offered in the EEA, Switzerland or the UK.
- **Self-hosted build.** Someone who builds from source with their own `firebase-client.local.json` gets their own project: their data, their Gemini plan and terms, and their own key. They also need their own signing key and App Check registration.
- **Runtime "bring your own Firebase project"** in the public APK is out of scope. It would need each person's project to set up Auth, Firestore, the rules, AI Logic and App Check for the owner-signed package. Whether Play Integrity can attest one signed APK to several Firebase projects is unverified.

### Stored shape and provenance
- `users/{uid}/settings/ai` holds `typesafeApiKey`. Removing the key deletes the field.
- `annotation.context` keeps `{exercise, effort, during, after}` and gains `model`, which is the versioned ID Jev returned or `gemini-3.1-flash-lite`.
- Older annotations without `model` stay valid.
- `previewText` appends `via <model>`.
- An accepted swap item gains `suggestedBy: <model>`.
- When a line has nothing to decide (the name is known and there are no phrases), `contextualize` returns `suggested` with no request. This works offline.

### Keep `backend/` until a follow-up
CI's required **Backend** check runs `backend/` tests. Deleting it would block every PR until branch protection and the `ci-workflow` spec change, which are outward-facing changes outside this scope. The README marks it as legacy and unused by the app.

### Tests without secrets
- Unit tests cover:
  - phrase splitting
  - `JevDecider` against a loopback `HttpServer`: request shape, header, pinned model, retries with `retry-after-ms`, non-retryable errors, validation, a missing key, and the key check's accepted, rejected and unchecked results
  - the Gemini schema and parsing via the injected generate function
  - fallback order
  - decision-to-annotation mapping, including that sets are never touched
  - swap mapping
  - key masking
- `integration_test/ai_settings_test.dart` runs on the emulators with an injected key check. It covers save and mask, a rejected key, saving while unchecked, removal, and a second account seeing no key.
- `tool/check_owner_rules.mjs` gains a cross-account read and write case for `settings/ai`.
- `integration_test/pending_review_test.dart` swaps in a fake decider. `tool/device_model_fixture.mjs` is deleted, and `tool/test_device.sh` just runs the suite.
- `tool/decision_benchmark.dart` replaces `backend/benchmark.mjs`. It runs the three representative notes against live Jev with the key from `typesafe.local.json` and prints latency, decisions, model and input tokens. The Gemini path is checked on a device, because `firebase_ai` needs the Flutter engine and App Check.

## Risks / Trade-offs

- [The key sits in plain text in Firestore and in the phone's offline cache, so anyone who gets into the account, a rooted phone, or the project owner's console can read it] → It is that account's own key and only that account uses it. Revoke it in the TypeSafe console and paste a new one. Exposure per leaked key is small: $0.042 per million input tokens and organization rate limits.
- [A wrong key saved while offline stays unchecked] → Jev's 401 sends every decision to the fallback, previews show `via gemini-3.1-flash-lite`, and the user can enter the key again.
- [Fallback prompts fall under the unpaid terms, which allow use for product improvement and human review] → Send only the line and its options. The owner accepts this while they are the only user, and linking billing switches to paid terms.
- [A self-service user of the public APK without a Jev key uses the fallback on `pawisdom`'s free quota and terms, and their notes live in the owner's project] → Link billing before anyone other than the owner uses `pawisdom`. App Check limits callers to genuine installs. People who want their own project build from source with their own config.
- [App Check rejects the fallback in a sideloaded release build until Play Integrity is set up for apps outside Google Play, and unenforcing ends on 2027-01-21] → Jev still answers. Record the Play Integrity setup as a release-build dependency, and register a debug token for development.
- [Jev's first-option bias and starting thresholds that haven't been tuned] → Keep the option order fixed, tune with the benchmark, and leave low-confidence phrases in the comment where the user can see them.
- [Phrase splitting cuts or joins a thought badly] → `comment` keeps the full text and the user can still correct.
- [`gemini-3.1-flash-lite` is superseded by `gemini-3.5-flash-lite`] → No shutdown date is announced. The ID is a single constant.
- [A long historical import exhausts the per-user fallback quota of 100 requests per minute] → Only fallback calls count against it, and failed lines become `retry`.

## Migration Plan

1. Register an App Check debug token for the Android app. Optionally put it in `firebase-client.local.json` as `APP_CHECK_DEBUG_TOKEN`. Confirm AI Logic monitoring is still off.
2. Run with `--dart-define-from-file=firebase-client.local.json`, sign in, open AI settings and paste a dedicated TypeSafe key. The app no longer reads `MODEL_ENDPOINT`, so the local backend and Ollama can stop.
3. For the benchmark only, also save `{"TYPESAFE_API_KEY": "…"}` as `typesafe.local.json`.

Rollback: revert the change, then run the backend and Ollama again with `MODEL_ENDPOINT`. Stored annotations work in both directions, because older code ignores `context.model`. The leftover `settings/ai` document is unused, and the user can delete it or revoke the key.

## Open Questions

- Starting thresholds (0.7 and 0.5). Revisit after a few weeks of notes and benchmark runs.
- Whether `via <model>` stays in the preview once the owner trusts the fallback order.
