# Design

## Context

Every `mipmap-*` folder in `android/app/src/main/res/` holds only Flutter's default `ic_launcher.png`. There is no `mipmap-anydpi-v26` folder, so Android 8+ falls back to a legacy bitmap that launchers place inside a plate, and Android 13+ can't theme it. `AndroidManifest.xml` already sets `android:icon="@mipmap/ic_launcher"`. `minSdk` comes from `flutter.minSdkVersion`, which is below 26, so the legacy bitmaps are still needed. The project has no `ios/` folder.

The approved artwork was drawn on the adaptive icon's 108 × 108 dp canvas. The mark fits the central 66 dp safe zone and is scaled to 86 % of the canvas around its centre. The background is a flat `#285C49`, which is the app's `ColorScheme.fromSeed` colour in `lib/main.dart`.

## Goals / Non-Goals

**Goals:**
- Generate every Android icon resource from one set of committed source files, with one repeatable command.
- Keep the foreground, monochrome and legacy icons pixel-aligned, so the mark looks the same on every launcher.

**Non-Goals:**
- A splash or launch-screen redesign (`launch_background.xml` stays as it is).
- Changing the in-app theme, or the app label (still an open owner decision under #2).
- Play Store listing graphics beyond the 512 px master, such as the feature graphic and screenshots.

## Decisions

- **Use `flutter_launcher_icons` rather than Android Studio's Image Asset tool.** It runs from the command line and in CI, its configuration lives in `pubspec.yaml`, and regenerating after an artwork tweak is one command. Image Asset is a manual GUI step that leaves no record of its inputs. This is the choice the PR records for issue #13.
- **Turn off the tool's foreground inset (`adaptive_icon_foreground_inset: 0`).** By default the tool wraps the foreground in a 16 % `<inset>`, which assumes a tightly cropped logo. The artwork already includes the safe-zone margin, so the default inset would shrink the mark a second time. Alternative considered: re-crop the artwork and keep the default inset. That splits the safe-zone math between the artwork and a tool default, which makes it harder to reason about.
- **Make the background a colour, not an image.** `adaptive_icon_background: "#285C49"` writes a colour resource and needs no bitmap at any density. It also keeps the icon in step with the theme seed if both change later.
- **Use 1024 px PNG layers as tool inputs and keep the SVGs beside them.** The tool only reads raster images. At 1024 px it only ever scales down (xxxhdpi foreground is 432 px). The SVGs are the editable source: the PNGs are rendered from them, and only the PNGs feed the generator.
- **Generate the legacy icons from a full-bleed square master.** The legacy `image_path` uses the 1024 px master, which crops to the 72 dp visible area so the mark has the same proportions as the adaptive icon. The 512 px copy of that master is the store icon.
- **Keep the artwork in `assets/icon/`, but don't declare it under `flutter: assets:`.** It stays with the project and is easy to find, but it isn't bundled into the APK.
- **Pin the tool to `^0.14.4`.** That version supports `adaptive_icon_monochrome` and the Dart 3.14 SDK range that CI uses (Flutter 3.50.1).

## Risks / Trade-offs

- [The tool ignores the inset key or changes it in a later release, and the mark comes out smaller] → Task 2 checks `mipmap-anydpi-v26/ic_launcher.xml` for an `inset` of `0%` (or no `<inset>` at all) before the commit.
- [Thin details (the 3.2 dp slit) blur at mdpi] → The slit stays at least two physical pixels wide at 48 px. The device check covers legibility at the real launcher size.
- [Launchers cache old icons] → Uninstall and reinstall, or restart the launcher, before the device check.
- [Raster layers are less crisp than a vector drawable on very high-density screens] → 432 px at xxxhdpi matches the platform's own recommended asset size. A vector foreground can replace it later without changing the spec.

## Migration Plan

1. `flutter pub get`, then `dart run flutter_launcher_icons`.
2. Build and install the debug APK, then check the launcher, recent apps and themed icons.

Rollback: revert the commit. The default Flutter icon files come back with it.
