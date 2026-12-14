# Tasks

## 1. Add the source artwork and generator

- [x] 1.1 Add the approved artwork to `assets/icon/`: `pawisdom_icon_512.png`, `pawisdom_icon_1024.png`, `pawisdom_foreground_1024.png`, `pawisdom_monochrome_1024.png`, `pawisdom_background_1024.png` and the matching `.svg` sources. Verify with Pillow (or `file`) that the 512 master is 512 × 512 with no alpha channel, and that the foreground and monochrome PNGs are 1024 × 1024 with transparency
- [x] 1.2 Add `flutter_launcher_icons: ^0.14.4` under `dev_dependencies` in `pubspec.yaml`, and add a `flutter_launcher_icons:` block with `android: true`, `ios: false`, `image_path: assets/icon/pawisdom_icon_1024.png`, `adaptive_icon_background: "#285C49"`, `adaptive_icon_foreground`, `adaptive_icon_monochrome` and `adaptive_icon_foreground_inset: 0`. Verify `flutter pub get` succeeds and `pubspec.lock` lists `flutter_launcher_icons`

## 2. Generate the Android icon resources

- [x] 2.1 Run `dart run flutter_launcher_icons`, and verify that `mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png` changed, that `mipmap-anydpi-v26/ic_launcher.xml` references `@color/ic_launcher_background`, `@drawable/ic_launcher_foreground` and `@drawable/ic_launcher_monochrome` with no non-zero inset, and that `values/colors.xml` defines `ic_launcher_background` as `#285C49`
- [x] 2.2 Verify that the legacy icons are 48, 72, 96, 144 and 192 px squares, and that a visual comparison sheet of the generated files shows the nib drop with no Flutter logo
- [x] 2.3 Add a short "App icon" section to `README.md` that names the artwork location and the regenerate command, and verify that the documented command regenerates identical files (`git status` is clean after running it again)
- [x] 2.4 Run `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `flutter test` and `flutter build apk --debug`, and verify that all of them succeed

## 3. Device verification

- [x] 3.1 Install the debug APK on a device, then verify on the home screen, in the app drawer and on the recent-apps screen that the nib drop shows unclipped with no Flutter logo (spec: "Launcher icon shows the Pawisdom mark", "Adaptive icon keeps the mark inside the safe zone")
- [x] 3.2 On an Android 13+ device, turn on themed icons and verify that the icon is drawn as the themed drop silhouette with the slit and hole cut out (spec: "Themed icon on Android 13 and later")

The owner personally checked 3.1 and 3.2 on a device on 2026-12-14 and confirmed both.

## Workflow follow-up

- Record the tool choice (`flutter_launcher_icons`) in the PR description, as issue #13 asks.
- Archive the change once the PR is merged, so the new `app-identity` requirements are synced into `openspec/specs/`.
