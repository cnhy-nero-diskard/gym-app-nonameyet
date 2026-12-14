# Spec Delta

## ADDED Requirements

### Requirement: Launcher icon shows the Pawisdom mark
The Android app SHALL use the Pawisdom "nib drop" icon (a cream drop with a nib slit and breather hole on Pawisdom green `#285C49`) wherever Android shows the app's icon, on every supported Android version, and SHALL NOT show the Flutter default logo.

#### Scenario: Home screen and app drawer
- **WHEN** the app is installed and the user opens the launcher's home screen or app drawer
- **THEN** the app's icon shows the cream nib drop on a green background, with no Flutter logo

#### Scenario: Recent-apps screen
- **WHEN** the app is open and the user opens the recent-apps screen
- **THEN** the app's entry shows the same nib drop icon

#### Scenario: Device older than Android 8
- **GIVEN** a device that does not support adaptive icons
- **WHEN** the app is installed
- **THEN** the launcher shows a square nib drop icon at the device's density

### Requirement: Adaptive icon keeps the mark inside the safe zone
On Android 8 and later, the launcher icon SHALL be an adaptive icon with separate background and foreground layers. The whole mark SHALL sit inside the adaptive icon safe zone, so no launcher mask shape clips it.

#### Scenario: Circle, squircle and rounded-square masks
- **GIVEN** a launcher that masks icons as a circle, a squircle or a rounded square
- **WHEN** it shows the app's icon
- **THEN** the drop's tip, sides and base are fully visible and the nib slit and hole stay legible

### Requirement: Themed icon on Android 13 and later
The adaptive icon SHALL include a monochrome layer, so Android 13 and later can draw the app as a themed icon when the user turns on themed icons.

#### Scenario: Themed icons turned on
- **GIVEN** a device on Android 13 or later with themed icons turned on
- **WHEN** the user views the app's icon on the home screen
- **THEN** the icon is drawn in the system's themed colours as the drop silhouette with the nib slit and hole cut out, not as a plain square or the full-colour icon

### Requirement: Store master icon kept in the repository
The repository SHALL contain a 512 × 512 opaque PNG of the icon, suitable for the Play Store listing, along with the source artwork the Android icon resources are generated from.

#### Scenario: Store master available
- **WHEN** a maintainer prepares the Play Store listing
- **THEN** a 512 × 512 PNG of the nib drop icon with no transparent pixels is available in the repository
