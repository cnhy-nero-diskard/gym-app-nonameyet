# app-identity Specification

## Purpose

Defines how the Android app identifies itself to the operating system and to Firebase, so installs, permissions and backend registration all refer to the same app.

## Requirements

### Requirement: Android application ID
The Android app SHALL be built with the application ID `dev.diskard.pawisdom` for every build type (debug, profile and release).

#### Scenario: Installed package name
- **WHEN** any build of the app is installed on an Android device
- **THEN** the device lists the installed package as `dev.diskard.pawisdom`

### Requirement: Firebase registration matches the application ID
The application ID SHALL match the Android app registered in the Firebase project the app is configured to use.

#### Scenario: Registered Android app
- **GIVEN** the app is built with client configuration for Firebase project `pawisdom`
- **WHEN** the Android apps registered in that project are listed
- **THEN** one of them has the package name `dev.diskard.pawisdom`

### Requirement: Health Connect privacy entry resolves under the application ID
The app SHALL expose its Health Connect permissions rationale under its application ID, so Health Connect can open it from the permission screens.

#### Scenario: Permissions rationale opens
- **GIVEN** the app is installed as `dev.diskard.pawisdom`
- **WHEN** the user opens the app's privacy information from Health Connect's permission screen
- **THEN** the app's health data privacy screen is shown
