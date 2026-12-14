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
