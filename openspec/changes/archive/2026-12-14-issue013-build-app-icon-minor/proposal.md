# Proposal

Source issue: [#13 Design and integrate the Pawisdom Android app icon](https://github.com/cnhy-nero-diskard/gym-app-nonameyet/issues/13), which tracks scope item 3 ("App icon") of [#2 Meet baseline release requirements](https://github.com/cnhy-nero-diskard/gym-app-nonameyet/issues/2). Prerequisite changes: none. It builds on the already archived `2026-12-14-issue002-build-android-app-id-major` only in that both changes add to `app-identity`.

## Why

The app still shows Flutter's default logo in the launcher, the recent-apps screen and the Play Store listing. It has no adaptive icon and no themed icon. The owner has approved a design, the "nib drop": a cream sweat drop (*pawis*) on Pawisdom green `#285C49` that is also a fountain-pen nib. It should ship before the first everyday install so the app is recognisable on the home screen.

## What Changes

- The Android launcher icon becomes the Pawisdom "nib drop" on every supported Android version:
  - an adaptive icon (`mipmap-anydpi-v26`) with a green background colour and a cream foreground layer
  - a monochrome layer so Android 13+ can draw it as a themed icon
  - legacy `ic_launcher.png` files for mdpi, hdpi, xhdpi, xxhdpi and xxxhdpi, replacing Flutter's logo
- The icon's sources are kept in the repo under `assets/icon/`: a 512 × 512 store master PNG, 1024 px layer PNGs, and the SVGs they were rendered from.
- `flutter_launcher_icons` is added as a dev dependency, and its configuration in `pubspec.yaml` generates the Android resources. This is the tool choice the issue asks the PR to record.
- Unchanged: the app label (`Workout journal`), the application ID, the launch (splash) background and the in-app theme. There is no `ios/` project, so iOS icons are out of scope.

## Capabilities

### New Capabilities
<!-- None. -->

### Modified Capabilities
- `app-identity`: adds a requirement that the launcher shows the Pawisdom icon as an adaptive icon with a themed (monochrome) variant and no Flutter default logo. The capability already covers how the app identifies itself to the operating system, and the launcher icon is the visual part of that identity.

## Impact

- `pubspec.yaml`: new dev dependency `flutter_launcher_icons` and a `flutter_launcher_icons:` configuration block. `pubspec.lock` updates.
- New `assets/icon/` folder (source artwork only, not declared as Flutter assets, so the app bundle does not grow).
- `android/app/src/main/res/`: replaced `mipmap-*/ic_launcher.png`; new `mipmap-anydpi-v26/ic_launcher.xml`, `drawable-*/ic_launcher_foreground.png`, `drawable-*/ic_launcher_monochrome.png` and an `ic_launcher_background` colour in `values/colors.xml`. `AndroidManifest.xml` already points at `@mipmap/ic_launcher` and stays as is.
- Devices: the new icon appears after reinstalling or updating the app. Some launchers cache icons until they restart.
- CI: no workflow change. `flutter pub get` picks up the new dev dependency.
