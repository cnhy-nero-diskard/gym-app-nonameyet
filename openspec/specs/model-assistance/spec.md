# model-assistance Specification

## Purpose

Defines how the app obtains AI-assisted decisions for workout notes and swaps: which models answer, how each account supplies its Jev key, how requests are reached and attested, what data leaves the device, and how answers stay separate from locally computed values.

## Requirements

### Requirement: Primary and fallback decision models

The app SHALL ask Jev by TypeSafe AI, pinned to a specific model version, for each AI-assisted decision. When the account has no Jev key, or Jev cannot be reached within its retry budget, rejects the request, or returns an answer that does not match the questions asked, the app SHALL ask Gemini 3.1 Flash-Lite through Firebase AI Logic the same questions.

#### Scenario: Jev answers

- **WHEN** Jev returns a valid answer to a decision request
- **THEN** the app uses Jev's answer
- **AND** the fallback model is not called

#### Scenario: Jev is unavailable

- **GIVEN** Jev is overloaded, rate-limited or unreachable after its retries
- **WHEN** the app needs a decision
- **THEN** the app asks Gemini 3.1 Flash-Lite and uses its answer

#### Scenario: Jev returns an invalid answer

- **WHEN** Jev's answer is missing a question or names an option the app did not offer
- **THEN** the app discards it and asks Gemini 3.1 Flash-Lite

### Requirement: Unanswered decisions stay retryable

When neither model answers, the app SHALL keep every locally parsed value and SHALL let the user retry the decision later.

#### Scenario: Both models are unreachable

- **GIVEN** the device is offline
- **WHEN** the user enters `Bench press 10kg 12x12rps (easy)`
- **THEN** the preview shows two sets of 12 reps at 10 kg
- **AND** the line offers a retry for its interpretation

#### Scenario: Swap suggestion fails

- **WHEN** neither model answers a swap request
- **THEN** the app says it could not suggest a substitute and the user can try again

### Requirement: Direct model access without a hosted service

The app SHALL reach both models directly from the device over HTTPS, without a hosted model service of its own.

#### Scenario: No model service is configured

- **GIVEN** a build with no model service address configured
- **WHEN** a signed-in user enters a line with a comment while online
- **THEN** the line's preview receives AI-assisted context

### Requirement: Per-account Jev key

Each account SHALL supply its own Jev API key in the app. The app SHALL store the key only in that account's private data and SHALL use it only for that account's decisions. An account without a key SHALL use the fallback model.

#### Scenario: Account without a Jev key

- **GIVEN** the signed-in account has not saved a Jev key
- **WHEN** the app needs a decision
- **THEN** it does not call Jev and asks Gemini 3.1 Flash-Lite instead

#### Scenario: Another account on the same device

- **GIVEN** one account has saved a Jev key on a device
- **WHEN** a different account signs in on that device
- **THEN** the second account cannot read the first account's key
- **AND** its decisions do not use that key

### Requirement: No Jev key in builds, source control or CI

App builds SHALL NOT contain a Jev API key. The key SHALL NOT be committed to the repository or provided to CI.

#### Scenario: Release build made in CI

- **WHEN** a release APK is built in CI
- **THEN** it contains no Jev API key
- **AND** the installed app runs and uses the fallback model until the user saves a key

#### Scenario: Benchmark key file is ignored

- **WHEN** the local key file used by the developer benchmark exists in a working copy
- **THEN** git does not offer to track it

### Requirement: Manage the Jev key in the app

The user SHALL be able to add, replace and remove their Jev key in the app. The app SHALL check a new key with Jev before saving it, SHALL NOT save a key Jev rejects, and SHALL show a saved key only in masked form. The key screen SHALL state that note lines with comments are sent to Jev, or to Gemini when Jev is unavailable.

#### Scenario: Save a working key

- **WHEN** the user enters a key that Jev accepts
- **THEN** the app saves it and shows only its last four characters
- **AND** the next decision is answered by Jev

#### Scenario: Rejected key

- **WHEN** the user enters a key that Jev rejects
- **THEN** the app says the key was rejected
- **AND** the previously saved key, or the absence of one, is unchanged

#### Scenario: Jev unreachable while saving

- **WHEN** the user saves a key while Jev cannot be reached
- **THEN** the app saves the key and says it could not be checked

#### Scenario: Remove the key

- **WHEN** the user removes their saved key
- **THEN** later decisions are answered by the fallback model

### Requirement: Fallback requests are attested

Requests to the fallback model SHALL carry a Firebase App Check attestation. Debug builds SHALL use a registered debug token, and release builds SHALL use Play Integrity, including release builds installed from outside Google Play. A release build SHALL NOT contain or use an App Check debug token.

#### Scenario: Debug build with a registered token

- **GIVEN** a debug build whose App Check debug token is registered for the Firebase project
- **WHEN** Jev is unavailable and the app asks the fallback
- **THEN** Firebase AI Logic accepts the request

#### Scenario: Unattested request

- **GIVEN** a build whose App Check attestation is missing or not registered
- **WHEN** the app asks the fallback
- **THEN** the request is rejected and the decision stays retryable

#### Scenario: Sideloaded release build

- **GIVEN** a release build signed with the release key and installed directly on a certified Android device, not from Google Play
- **AND** the Firebase project's App Check accepts that release certificate through Play Integrity for apps outside Google Play
- **WHEN** Jev is unavailable and the app asks the fallback
- **THEN** Firebase AI Logic accepts the request

#### Scenario: Release build made with a debug token configured

- **GIVEN** the build configuration includes an App Check debug token
- **WHEN** a release APK is built from it
- **THEN** the APK does not contain the token
- **AND** the installed app attests only through Play Integrity

### Requirement: Minimal data leaves the device

A decision request SHALL contain only the note line or planned exercise being decided, the phrases or options to choose from, and each question's instructions. It SHALL NOT contain account identifiers, the email address, other notes, history, or saved rules.

#### Scenario: Classify a comment

- **WHEN** the app asks for a decision about `Cable lateral raise 5kg 10rps (painful but no lingering aches)`
- **THEN** the request contains that line and the phrases `painful` and `no lingering aches`
- **AND** it contains nothing that identifies the account

### Requirement: Models choose and local code computes

A model answer SHALL only choose among options the app supplied: observation kinds, known exercise names, or available swap options. It SHALL NOT set or change weights, reps, units, set counts, dates or durations.

#### Scenario: A model answer leaves the sets unchanged

- **WHEN** a model answers for `Plated seated row 26.3x28.8x31.3kg 12x12x10rps (easy)`
- **THEN** the preview shows 12 reps at 26.3 kg, 12 at 28.8 kg and 10 at 31.3 kg, as parsed on the device

### Requirement: Record the answering model

Each AI-assisted annotation and each accepted swap suggestion SHALL record the model version that produced it. The annotation preview SHALL show that model.

#### Scenario: Jev answers a line

- **WHEN** Jev classifies a line's comment
- **THEN** the annotation records the Jev model version that answered, such as `jev-1.14.0`
- **AND** the preview shows it

#### Scenario: The fallback answers a line

- **WHEN** Gemini 3.1 Flash-Lite classifies a line's comment
- **THEN** the annotation records and shows `gemini-3.1-flash-lite`

### Requirement: Skip the model when nothing needs deciding

When the local parser has found the exercise name and the line has no comment, the app SHALL complete the line's interpretation without a model request.

#### Scenario: Plain line while offline

- **GIVEN** the device is offline
- **WHEN** the user enters `Bench press 10kg 12x12rps`
- **THEN** the line's interpretation completes without offering a retry
