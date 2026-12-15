# Spec Delta

## MODIFIED Requirements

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
