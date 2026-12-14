# Release builds

This guide covers signing, building, checking and installing Pawisdom release APKs.

Pawisdom is bring-your-own-infrastructure. Each person runs it on their own Firebase project, with their own Jev key, billing and signing key.

## The release key

Every release of `dev.diskard.pawisdom` must be signed with the same key. Android installs an update only when its signer matches the installed app's signer. The future in-app updater depends on that, and so does Android developer verification. Release builds never fall back to the debug key: without a complete signing configuration, `flutter build apk --release` stops with an error before it produces an APK.

### Create the key

Run this once, in your own terminal:

```sh
tool/create_release_key.sh
```

The tool:
- asks for a password twice without echoing it (at least 12 characters, no backslashes)
- creates `~/.config/pawisdom/release/pawisdom-release.jks`, a PKCS12 keystore with one RSA 4096 key, alias `pawisdom`, valid for 10,000 days
- writes `~/.config/pawisdom/release/key.properties` beside it at mode 600
- prints the certificate's SHA-256 and SHA-1 fingerprints

It refuses to run if either file already exists, so it can't replace a release key. Use `--dir <folder>` to put the files somewhere else.

PKCS12 keystores use one password for the store and the key, so `key.properties` repeats it:

```properties
storeFile=/Users/you/.config/pawisdom/release/pawisdom-release.jks
storePassword=…
keyAlias=pawisdom
keyPassword=…
```

### Point Gradle at it

Gradle reads `android/key.properties`, or the file named by the `PAWISDOM_KEY_PROPERTIES` environment variable:

```sh
export PAWISDOM_KEY_PROPERTIES="$HOME/.config/pawisdom/release/key.properties"
```

- A relative `storeFile` is resolved against the properties file's folder, and a leading `~/` means your home folder.
- Git ignores `key.properties`, `*.jks`, `*.keystore` and `*.p12` anywhere in the working copy. Still, keep the real files outside the repository.

### Record the fingerprint

The release certificate's SHA-256 fingerprint is public: every APK carries it. Commit it as uppercase hex without colons, so the release check and anyone downloading an APK can compare signers:

```sh
echo <SHA-256 without colons> > android/release-certificate.sha256
```

To read it again from the keystore:

```sh
keytool -list -v -keystore ~/.config/pawisdom/release/pawisdom-release.jks -alias pawisdom
```

### Back up the key

Keep two independent copies, made right after creating the key:

1. **Password manager:** a new item that holds the password, with `pawisdom-release.jks` attached.
2. **Offline:** an encrypted disk image or encrypted USB drive holding `pawisdom-release.jks`. Keep the password with it only if the drive itself is encrypted with a different secret.

Test a restore once. Copy the keystore from a backup into a temporary folder, write a `key.properties` there that points at it, then build and check against it:

```sh
PAWISDOM_KEY_PROPERTIES=/path/to/restored/key.properties tool/build_release.sh personal
```

The check must report the fingerprint in `android/release-certificate.sha256`.

### If the key is lost

A lost key can't be recovered.
- Installed releases can't be updated: every device has to uninstall Pawisdom and install a build signed with a new key.
- Uninstalling clears local app state and Health Connect access. Notes in Firestore come back after signing in.
- The new fingerprint has to be registered in Firebase and in App Check.
- Android developer verification can't register the package without the original key.

That's why the backups matter.

### If the key is compromised

- Rotate it with APK Signature Scheme v3.1:
  1. Create a new key.
  2. Run `apksigner rotate --out lineage.bin --old-signer --ks <old.jks> --new-signer --ks <new.jks>`.
  3. Sign later releases with both keys and the lineage: `apksigner sign --ks <old.jks> --next-signer --ks <new.jks> --lineage lineage.bin <apk>`. The Gradle setup signs with one key, so this step changes the build too.
- Devices on Android 9 or later accept the rotated signer. Devices on Android 7–8.1 (API 24–27) keep verifying the original signer through the v2 signature.
- Register the new fingerprint in Firebase and App Check, and update `android/release-certificate.sha256`.

## Build and check a release

There are two kinds of release build. The difference is what goes into the APK, and the release check inspects the APK itself to confirm it.

| | Personal | Public |
|---|---|---|
| Firebase config | Your `firebase-client.local.json`, compiled in | None |
| Who installs it | You, on your own devices | Anyone, once the app can connect to their own Firebase project at runtime |
| File name | `pawisdom-<version>+<code>-personal.apk` | `pawisdom-<version>+<code>-public.apk` |

Build one with:

```sh
tool/build_release.sh personal
tool/build_release.sh personal --build-name 0.2.0 --build-number 2   # a later release
```

The wrapper:
1. runs `flutter build apk --release`: personal builds use `--dart-define-from-file=firebase-client.local.json` (or the file in `PAWISDOM_DEFINE_FILE`), and public builds refuse any `--dart-define`
2. runs the release check in the matching mode
3. copies the APK and a `.sha256` file to `build/release/`

Each new release needs a higher `--build-number` than the one installed, or Android won't treat it as an update.

To check any APK directly:

```sh
tool/check_apk.sh build/release/pawisdom-0.1.0+1-personal.apk --personal
tool/check_apk.sh build/release/pawisdom-0.1.0+1-public.apk --public
```

The check fails when:
- the APK has more than one signer, a debug signer, or a signer other than the one in `android/release-certificate.sha256`. You can override the expected signer with `--cert <sha256>` or `PAWISDOM_RELEASE_CERT`, for example to test with a throwaway key.
- the package isn't `dev.diskard.pawisdom`
- it contains your Jev key (from `local.properties` or `typesafe.local.json`) or the `APP_CHECK_DEBUG_TOKEN` from the define file. This applies to both modes.
- in public mode, it contains any Firebase client configuration: a Google API key, a Firebase Android app ID, or the values in your define file

The check unpacks the APK before scanning, because compressed entries hide text. It reports matches by name and APK entry, never by value. In personal mode a Firebase match is only a warning, and the check ends with a reminder that the file is personal.

## Install a personal build

1. A release is signed with a different key from debug builds, so uninstall any debug build first: `adb uninstall dev.diskard.pawisdom`. This clears local app state and Health Connect access, but your notes are in Firestore and come back after you sign in.
2. Install with `adb install build/release/pawisdom-<version>+<code>-personal.apk`, or copy the file to the phone yourself. For later releases, use `adb install -r` to update in place.
3. Grant Health Connect access again when the app asks.

Never attach a personal APK to a GitHub release, issue or pull request, or share it in a chat or a shared drive. It carries your Firebase project's client configuration.

## Distribution

- **Now: personal builds only.** They go straight to the owner's own devices.
- **Public releases wait for the runtime Firebase connection.** Until the app can connect to a Firebase project its user supplies, a public APK either can't do anything or would point at someone's personal project. That feature is a separate change. Public releases also need:
  - **A GitHub Actions release workflow.** It runs on `v*.*.*` tags reachable from `main`, in a protected `release` environment that only the owner can approve. That environment holds only the base64 keystore and the `key.properties` values. The job:
    1. writes `key.properties` under `$RUNNER_TEMP` and sets `PAWISDOM_KEY_PROPERTIES`
    2. runs `tool/build_release.sh public` with the version derived from the tag
    3. publishes the APK with its `.sha256`

    It gets no Firebase config, Jev key or debug token. Its signing secrets need a change to CI's "Isolated checks" requirement.
  - **An in-app updater.** It checks the package name, a higher version code, the `.sha256` asset and that the new APK's signer matches the installed app. Android also refuses an update from another signer. It needs `REQUEST_INSTALL_PACKAGES`.
- **Android developer verification.** Google is extending developer verification to all certified Android devices in 2027. It started on 2026-09-30 in Brazil, Indonesia, Singapore and Thailand. Once it applies, installing a directly downloaded APK needs the developer to be verified and `dev.diskard.pawisdom` to be registered with an APK signed by this key. `adb install` stays exempt. A free Android Developer Console account covers up to 50 devices, and a Play Console account can register apps distributed outside Play. Register before it reaches your country.
