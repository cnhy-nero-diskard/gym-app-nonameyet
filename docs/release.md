# Release builds

This guide covers signing, building, checking and installing Pawisdom release APKs.

Pawisdom is bring-your-own-infrastructure. Each person runs it on their own Firebase project, with their own Jev key, billing and signing key.

## The release key

Every release of `dev.diskard.pawisdom` must be signed with the same key. Android installs an update only when its signer matches the installed app's signer. The in-app updater depends on that, and so does Android developer verification. Release builds never fall back to the debug key: without a complete signing configuration, `flutter build apk --release` stops with an error before it produces an APK.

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
| Who installs it | You, on your own devices | Anyone, from a stable GitHub release ([Stable releases](#stable-releases)) |
| File name | `pawisdom-<version>+<code>-personal.apk` | `pawisdom-<version>+<code>-public.apk` |
| Version code | Above the personal high-water mark | Above the personal high-water mark |

A personal build is now also the transition build: on a device with no saved connection, it offers to move the installation to the project compiled into it. See [Move a personal installation](#move-a-personal-installation).

Build one with:

```sh
tool/build_release.sh personal --build-number 4
tool/build_release.sh personal --build-name 0.2.0 --build-number 5   # a later release
```

The wrapper:
1. runs `flutter build apk --release`: personal builds use `--dart-define-from-file=firebase-client.local.json` (or the file in `PAWISDOM_DEFINE_FILE`), and public builds refuse any `--dart-define`. When Gradle can't download from the network, such as a `429 Too Many Requests` from Maven Central, it waits 2 minutes and builds again, then 5 minutes. `PAWISDOM_NETWORK_RETRY_WAITS` sets those waits in seconds (`120 300` by default); set it empty to build only once.
2. runs the release check in the matching mode
3. copies the APK and a `.sha256` file to `build/release/`

Each new release needs a higher `--build-number` than the one installed, or Android won't treat it as an update. A personal build also refuses a code at or below the high-water mark: see [Version codes](#version-codes).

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

The check unpacks the APK before scanning, because compressed entries hide text. Each entry gets its own folder, so names that differ only in case can't collide on macOS. It reports matches by name and APK entry, never by value. In personal mode a Firebase match is only a warning, and the check ends with a reminder that the file is personal.

To smoke-test a public APK on an emulator, as the release workflow does before publishing:

```sh
tool/smoke_public_apk.sh build/release/pawisdom-0.2.0+6-public.apk
```

It runs the public check first, so a personal build stops there before any device is touched. Then it installs the APK fresh and expects setup (**Connect Firebase** with file import) rather than sign-in or the migration gate, and the version code from the file name. It uninstalls Pawisdom first, which clears the app's data, so it refuses anything but an emulator.

## Install a personal build

1. A release is signed with a different key from debug builds, so uninstall any debug build first: `adb uninstall dev.diskard.pawisdom`. This clears local app state and Health Connect access, but your notes are in Firestore and come back after you sign in.
2. Install with `adb install build/release/pawisdom-<version>+<code>-personal.apk`, or copy the file to the phone yourself. For later releases, use `adb install -r` to update in place.
3. Grant Health Connect access again when the app asks.

Never attach a personal APK to a GitHub release, issue or pull request, or share it in a chat or a shared drive. It carries your Firebase project's client configuration.

## Version codes

Personal and public builds install over each other, so their version codes share one sequence. `android/personal-high-water-mark` records the highest code ever issued to a personal, transition or repair build, including manual builds. It started at 3, the highest personal code built before the transition build. If you ever installed a higher personal code, raise the mark to it first.

A public APK you build and install yourself, for example to test a release before tagging it, takes a code too. Raise the mark to its code before installing it, like a personal build, so no stable release reuses it.

- `tool/build_release.sh personal` refuses a code at or below the mark, before building and again on the finished APK.
- Before installing a personal build, raise the mark to its code on `main`. Builds made on other branches or machines then can't reuse it.
- Allocate codes like this:
  - **Transition build:** above every personal code, which is the mark.
  - **Repair build:** a transition build for a device that already runs a public release. It needs a code above that public release's code, which you can read with `adb shell dumpsys package dev.diskard.pawisdom | grep versionCode`.
  - **Every public release:** above the mark, so it installs over any personal, transition or repair build, and above every published release. Its code is the build number in `pubspec.yaml` at the tagged commit: see [Prepare a release](#prepare-a-release).

Personal builds have no updater. A device on a repair build returns to public releases when you install the next public release directly, with `adb install -r` or by opening the downloaded APK. Its code is above the mark, which you raised for the repair build, so it installs over it and keeps the app's data.

## Move a personal installation

Personal builds before the transition build kept their Firebase project only in the APK. A public release can't tell which project that data belongs to, so the move happens in a transition build: a personal build at the current version of the app.

1. Build it with `tool/build_release.sh personal --build-number <code above the mark>` and raise the mark on `main`.
2. Install it over the personal build with `adb install -r`. Don't uninstall first: changes that haven't synced live only on the device.
3. Open Pawisdom and tap **Start the move**. It saves the compiled project on the device, scopes the rest timer and Health Connect settings to the project, then waits until the signed-in account’s changes have synced. Earlier signed-out accounts may still have queued changes; Pawisdom warns about this and preserves the project’s Firestore cache if you disconnect. Sign in to those accounts while online to recover their changes. If the app closes, the move continues the next time it opens.
4. Install the next public release over it.

A transition build never imports its compiled project again once the move completed, even after you disconnect it.

If a public release finds a personal build's data, or a move that hasn't finished, it shows a migration gate. The gate doesn't start Firebase or offer another project, and leaves the data untouched. To recover, install a repair build over the public release, without uninstalling: a transition build whose code is above the installed public release (see [Version codes](#version-codes)). It finishes the move, including pending writes. Then install the next public release directly.

Keep the transition build until every device you own has moved to public releases.

## Stable releases

Stable releases are GitHub Releases of this repository. Each one holds release notes, one universal `pawisdom-<version>+<code>-public.apk` and its `.apk.sha256`. The release workflow builds them from a release tag, which only the owner can create. Nothing else publishes a release, and nobody attaches files by hand.

### What makes a tag eligible

`tool/release.py check` decides, before any signing secret is released. A tag is eligible only when:

- it is `vMAJOR.MINOR.PATCH` with plain numbers: no leading zeros, and no suffix such as `-rc.1` or `+5`. Prereleases are never published.
- it points to a commit on `main`. Annotated and lightweight tags both work; an annotated tag is resolved to its commit.
- that commit includes the runtime Firebase connection: the merge of [PR #20](https://github.com/cnhy-nero-diskard/pawisdom/pull/20). A public build of an older revision can't connect to anything.
- its version is above every published release's version.
- the version code, the build number in that commit's `pubspec.yaml`, is a valid Android code (1 to 2,100,000,000). It is above every published release's code and above the high-water mark on **current** `main`, not the mark in the tagged commit.

The check fails closed. A shallow clone, a missing `main`, a missing or unreadable mark, an unreadable release history, or a published release without exactly one public APK all make the tag ineligible.

The workflow builds with the tag's version, without the `v`, as the version name, and the reviewed build number from `pubspec.yaml` as the version code. It never derives a code from a run number or a retry.

To run the check yourself, from a full clone, use `tool/release_tag.sh --dry-run` for the version on `main`, or for an existing tag:

```sh
git fetch origin --tags
python3 -I tool/release.py check --tag v0.2.0
```

### Prepare a release

1. **Work out the version.** Run `git fetch origin`, then `python3 -I tool/release.py next --bump minor` (or `major`, `patch`). It prints the next version above `main`'s and every published version, with a code above `main`'s, every published code and the mark on `main`, for example `0.2.0+6`. Leave a gap in the code only if you know a repair build will need it.

   Like `check` and `protections`, it reads the GitHub repository that `origin` points to. Set `GITHUB_REPOSITORY` to name another, and `GITHUB_TOKEN` to sign in. For the public repository, `next` and `check` need no token; `protections` needs one with admin access, to read release immutability.
2. **Set it in a pull request.** Set `version:` in `pubspec.yaml` to that value. Merge it like any other change, so the code is reviewed and on `main`, and let CI pass on `main`. Coordinate manual repair builds and other version-code reservations with releases: wait for any in-flight release to finish before raising the mark or allocating a code.
3. **Start the release.** Check first, then tag:

   ```sh
   tool/release_tag.sh --dry-run
   tool/release_tag.sh -m "Pawisdom 0.2.0" -m "What changed, in a few lines."
   ```

   The script fetches `main` and tags its tip as `v<version>` from its `pubspec.yaml`, whatever you have checked out. Before it pushes anything, it runs the protections check and the eligibility check against the published releases, and then it pushes only that tag. A failed check or a dry run leaves no tag behind. The tag message becomes the release notes, which users see in the release and in the app. Without `-m`, the tag has only the title `Pawisdom <version>`, and the notes are generated from the merged pull requests.

The script finds GitHub from `origin` and signs in with `gh auth token`; set `GITHUB_REPOSITORY` and `GITHUB_TOKEN` to override them.

Or ask an agent. On an explicit request such as "release minor" or "merge PR 30 and release patch", the [`merge-pr` skill](../.agents/skills/merge-pr/SKILL.md) does steps 1 to 3: it opens and merges the version pull request when `main` needs one, waits for CI on `main`, runs the script and watches the run. A merge alone never releases.

If the mark moves above the code before you release, for example for a repair build, the script refuses: raise the build number in a new pull request and run it again. A pushed tag that the workflow refused stays unreleased. Tags can't be moved or reused, so release the fix under the next patch version.

### Tag protection

Release tags decide what gets signed, so only the owner can create them and nobody can move or delete them. Set up two tag rulesets under Settings → Rules → **Rulesets** → New ruleset → **New tag ruleset**:

1. **Release tags: owner only.** Enforcement **Active**, target `v*` (Include by pattern), rule **Restrict creations**. Add **Repository admin** to the bypass list, so only the owner can push a new release tag.
2. **Release tags: immutable.** Enforcement **Active**, target `v*`, rules **Restrict updates**, **Restrict deletions** and **Block force pushes**. Leave the bypass list empty.

The read-only preflight checks matching refs and rule types, but GitHub omits `bypass_actors` for callers without ruleset write access. Verify both bypass lists in this UI before the first release and after any ruleset change; a passing preflight does not prove who can bypass a rule.

Also turn on **Release immutability** under Settings → General → **Releases**. It is required: the script doesn't tag while the setting is off or can't be read. Once a release is published, GitHub then refuses any change to its assets and tag. Releases published before you turned it on stay mutable; the tag rulesets still protect their tags, and the workflow never replaces a published asset.

### Who can start a release

The release tag is the approval: once it's pushed, nothing pauses the run. Three settings keep that safe:

- Only you can create a release tag ([Tag protection](#tag-protection)).
- Only runs for release tags can use the `release` environment and its signing secrets ([Set up the release environment](#set-up-the-release-environment)).
- The tagged commit must already be on `main`, which only reviewed merges reach, and pass the eligibility check.

So check what will be signed before you tag, not after. Review what changed since the last release in the files the signing job runs: `git diff <last tag> origin/main -- .github/workflows tool android pubspec.yaml`. A change you don't recognise there is a reason not to release.

To stop a release that has started, cancel the run under Actions. Nothing is published before **Publication** marks the release stable; a run cancelled earlier leaves at most an unpublished draft.

### Set up the release environment

Do this once, before the first release tag. These are live repository settings, so do them yourself.

1. **Create the environment.** Settings → Environments → **New environment**, named `release`.
2. **Leave Required reviewers off.** The release tag is the approval ([Who can start a release](#who-can-start-a-release)). If you tick it anyway, every release waits in Actions until you approve it, and the checks still pass.
3. **Limit it to release tags.** Under **Deployment branches and tags**, choose **Selected branches and tags**, then **Add deployment branch or tag rule** with ref type **Tag** and the pattern `v*.*.*`. Add no branch rule.
4. **Add the signing secrets to the environment.** Never add them to the repository or an organization: only the signing job, in an environment that admits only release tags, can then read them. `gh secret set` reads each value from a pipe or a prompt, so it stays out of your shell history:

   ```sh
   base64 < ~/.config/pawisdom/release/pawisdom-release.jks | tr -d '\n' \
     | gh secret set PAWISDOM_KEYSTORE_BASE64 --env release
   gh secret set PAWISDOM_STORE_PASSWORD --env release   # paste the keystore password
   gh secret set PAWISDOM_KEY_PASSWORD --env release     # the same password: PKCS12 keeps one
   printf pawisdom | gh secret set PAWISDOM_KEY_ALIAS --env release
   ```

5. **Protect release tags and turn on release immutability** as described in [Tag protection](#tag-protection).
6. **Check the settings** from a clone:

   ```sh
   GITHUB_TOKEN="$(gh auth token)" python3 -I tool/release.py protections --tag v0.2.0
   ```

   Every check line must start with `ok`; the final `NOTE` is a manual UI check, not a failed check. Eligibility has `contents: read` and `actions: read` for the environment and deployment-branch-policy APIs; it has no Actions write permission or signing secrets. The read-only token cannot inspect ruleset bypass lists; verify those in the Settings UI as described in [Tag protection](#tag-protection). The workflow runs the same check first and fails closed on any unreadable setting except release immutability. Reading that needs admin access, which a workflow token can't have, so the workflow passes `--workflow-token` and only notes it. The check by `tool/release_tag.sh`, with your own access, is the binding one, so never push a release tag by hand. A local probe does not prove the configured token can read the settings: on the first release, check that the Eligibility summary passes with the workflow token. If the repository becomes private and the token can't read them, the check fails closed.

### The release workflow

`.github/workflows/release.yml` runs on every pushed tag that looks like `v1.2.3`; start it with `tool/release_tag.sh`. Its jobs run in order, each with only the access it needs. None of them gets Firebase configuration, a Jev key or an App Check debug token.

| Job | Access | What it does |
|---|---|---|
| Eligibility | Contents and Actions read | `tool/release.py protections`, then `tool/release.py check`. The Actions read permission lets it inspect the release environment and deployment tag policy. The job summary lists the tag, commit, version, code and APK name. It also has a `NOTE` that this token can't read release immutability: that is expected, because `tool/release_tag.sh` checked it before tagging. If the token does read the setting as off, the job fails. |
| Signed build | Read; the `release` environment | Runs only for release tags. It is the only job with the signing secrets. `tool/sign_release.sh` restores the key under `$RUNNER_TEMP`, runs `tool/build_release.sh public`, removes the key on every exit and hands on only the APK and its `.sha256`, as a run artifact kept for one day, with the APK's SHA-256 as the job's digest. It uses no caches: a restored cache could change files the job runs next to the key. A Gradle network error, such as a rate limit from Maven Central, makes the build wait and run again instead. |
| Public start | Read | `tool/smoke_public_apk.sh` on a new emulator. |
| Publication | Contents write; no secrets | `tool/release.py publish`. It checks the tag and versions again, then checks that the pair matches the digest. It stages notes and both files in a draft and downloads them to verify them. Immediately before promotion, it refreshes `origin/main`, re-reads published releases, and reruns eligibility; a now-stale release stays a draft. It checks the tag once more, then marks the release stable and latest. |

Releases run one at a time. `queue: max` lets up to 100 pending runs wait instead of replacing the previous pending tag; additional runs beyond that limit are canceled and must be re-run. Queued runs recheck current main and published history before signing and again before promotion, so a lower or stale version cannot replace a newer release. GitHub's queue order is based on when runs start waiting, not tag dispatch time. The final eligibility read and GitHub's promotion are not atomic, so coordinate manual repair-code allocation and any out-of-band publication with releases; a change after that final read can still race promotion.

### Recover a failed release

Before promotion, a failed run leaves its staged files in an unpublished draft, and any previous stable release remains available. Once the promotion request is attempted, however, GitHub may have published the release even if the response or the later latest-release lookup failed. Read the job summary before retrying; publication code reconciles the specific release and latest state without changing published assets.

- **Eligibility failed.** Nothing was signed. If a protection is missing, fix the setting and use **Re-run all jobs**. If the tag itself is ineligible, it can't be moved: fix `main` and release the next patch version.
- **Signed build or Public start failed.** Nothing was uploaded. For a passing problem, such as an emulator that didn't boot or Maven Central still refusing downloads after the build's retries, use **Re-run failed jobs**. Otherwise fix the cause on `main` and release the next patch version.
- **Publication failed before promotion.** If the summary says the release was not published and remains a draft, a passing problem such as an interrupted upload can be retried with **Re-run failed jobs** within a day, while the run's artifact still exists. Publication resumes the workflow-created draft, replaces its unpublished leftovers, verifies the pair and then promotes it. If the artifact has expired, use **Re-run all jobs**, which builds the same commit and code again.
- **Promotion was attempted.** If the summary says the release was published but latest verification failed, do not retry: inspect the existing release and the latest stable release in GitHub. If the summary says publication status is unknown, inspect the existing release and latest state before any retry. A retry refuses an already-published tag without changing it.
- **Publication refuses the draft.** It leaves a draft alone when someone else created it, when it holds files other than the pair, or when the tag has several drafts. Open the draft under Releases, and if you want to keep anything, compare its APK's `shasum -a 256` with the run's digest. Then delete the drafts for the tag and re-run Publication.
- **The tag moved, or a digest doesn't match.** Treat it as tampering and don't re-run. Delete the draft, check the tag rulesets and the environment, and find out what happened before you release the next patch version.

To halt distribution, disable the workflow under Actions → Release → **Disable workflow**. Published releases are never edited or replaced: ship a correction as a higher version with a higher code.

### Dry run

Before the first release, and after changing the workflow or the release scripts:

1. Run `flutter test test/release`. It uses fixture repositories and a fake GitHub API, and nothing reaches GitHub.
2. Build a real pair with a throwaway key. Create the key with `keytool` in a temporary folder and export it in the four `PAWISDOM_*` secret variables, its fingerprint in `PAWISDOM_RELEASE_CERT`, and a temporary `RUNNER_TEMP`. Then run `tool/sign_release.sh 0.2.0 6 <tmp>/assets`.
3. Run `tool/smoke_public_apk.sh <tmp>/assets/pawisdom-0.2.0+6-public.apk` on an emulator.
4. Publish that pair to the fake API: `PAWISDOM_DRY_RUN_ASSETS=<tmp>/assets flutter test test/release/dry_run_test.dart`.
5. Run `tool/release_tag.sh --dry-run`. It runs the protections check from [Set up the release environment](#set-up-the-release-environment) and the eligibility check for the version on `main` against GitHub, and creates no tag.

The first real tag then runs straight through: no job waits for approval.

### Walk-through: the first release

The state before the first release:

- The mark on `main` is **5**. The transition (bridge) build is code **4**, reserved in [PR #21](https://github.com/cnhy-nero-diskard/pawisdom/pull/21). The device check on 2026-12-16 then installed a locally built public APK with code **5** on the owner's phone, so the mark covers it too.
- No release is published.

So the first release needs a code above 5. `tool/release.py next --bump minor` suggests `0.2.0+6`. With `pubspec.yaml` at `0.2.0+6`, `tool/release_tag.sh` tags `v0.2.0`, and the check reports `pawisdom-0.2.0+6-public.apk`. Code 6 installs over both bridge 4 and the test build 5.

A device that skipped the bridge reaches the migration gate in 0.2.0+6. It needs a **repair build**: a transition build above the installed public code.

1. Pick the repair code above every code issued so far: 7.
2. Raise the mark to 7 on `main` in a pull request, then build and install the repair build: `tool/build_release.sh personal --build-number 7`, and `adb install -r` without uninstalling.
3. The next release needs a code above 7. If `main` already had `0.2.1+7` for it, the script now refuses `v0.2.1`. Raise it to `0.2.1+8` in a pull request (`tool/release.py next --bump patch` prints that) and run `tool/release_tag.sh` again.
4. Install 0.2.1+8 on the repaired device directly. It's above 7, so it installs over the repair build and keeps the app's data. That device then follows stable releases again.

## Distribution

- **Personal builds** go straight to the owner's own devices, never through a release.
- **Stable public releases** come only from the release workflow, from a release tag only the owner can create ([Stable releases](#stable-releases)). A public build carries no Firebase configuration: its users connect their own project at runtime ([#17](https://github.com/cnhy-nero-diskard/pawisdom/issues/17)).
- **In-app updates** are optional and stable-only. Public builds check GitHub anonymously at launch at most once per rolling 24 hours, including failed attempts. Checks work before Firebase setup and sign-in. Personal and debug builds have no updater.
- **Android developer verification.** Google is extending developer verification to all certified Android devices in 2027. It started on 2026-09-30 in Brazil, Indonesia, Singapore and Thailand. Once it applies, installing a directly downloaded APK needs the developer to be verified and `dev.diskard.pawisdom` to be registered with an APK signed by this key. `adb install` stays exempt. A free limited-distribution account covers a capped number of devices (reported as 20 or 50), and a Play Console account can register apps distributed outside Play. Register before it reaches your country; tracked in [#18](https://github.com/cnhy-nero-diskard/pawisdom/issues/18).

### First installation and direct recovery

1. If you are moving from a personal build, [complete the transition first](#move-a-personal-installation). Keep the existing installation and its data.
2. Open [Pawisdom releases](https://github.com/cnhy-nero-diskard/pawisdom/releases) and choose the latest stable release. Download the matching `-public.apk` and `.apk.sha256` files. The first build with the updater needs a direct install.
3. In the download directory, run `shasum -a 256 -c <apk-filename>.sha256` with the actual filename. From a trusted checkout, run `tool/check_apk.sh <path-to-apk> --public` to check the package and signing certificate too. Stop if either check fails.
4. Open the APK on Android and confirm installation, allowing the browser or file manager as an install source if needed. With a connected test device you can use `adb install -r <path-to-apk>`. On a fresh install, [connect your project](../README.md#connect-the-app).

If discovery or download fails, retry later from Settings or repeat these steps with a higher code signed by the same key. Do not uninstall to fix a package, version or signer error. Uninstalling clears device settings and unsynced work. If a published build is faulty, publish a fix with a higher code.

### Update between workouts

1. Finish logging, then open **Settings → Check for updates**. A manual check also shows skipped versions. Read the notes and tap **Download**, **Later** or **Skip this version**. The progress ring replaces Settings during download. Tap its × to cancel.
2. Pawisdom checks the paired SHA-256, Android signature, sole signer, package, version name and higher build code. Failed downloads are discarded. After verification tap **Install**. If you started another workout, finish it first and use **Settings → Resume update**.
3. If asked, tap **Open settings**, allow Pawisdom as an install source and return. Pawisdom uses `REQUEST_INSTALL_PACKAGES` and shares the verified APK through a temporary read grant. Confirm **Update** in Android. If you decline, resume from Settings when ready. After restarting the app, check again to download a fresh copy.
4. Reopen Pawisdom. The app compares its installed code with the requested code and clears temporary update files on startup. You can revoke install-source access in Android settings.

For a device rehearsal, use two sequential builds signed with the same test key on an isolated emulator and a demo project. Record the project, change the rest duration, and finish a distinctive workout on the first build. Follow the update flow above, including declining and retrying. Check the new code with `adb shell dumpsys package dev.diskard.pawisdom | grep versionCode`. Confirm the project and rest duration are unchanged and the workout opens in History. On a debuggable test fixture, verify `adb shell run-as dev.diskard.pawisdom ls cache/updates` shows no APK after restart. Keep fixtures private and separate from published builds.

## Firebase setup for a release build

Do these steps once per Firebase project, in that project's console. They change live settings, so do them yourself or approve each one. The examples use the owner's project `pawisdom`; replace it with your project ID.

### Register the release certificate

Add the release certificate's SHA-256 to the Android app `dev.diskard.pawisdom`:

```sh
firebase apps:list ANDROID --project pawisdom                          # find the app ID
firebase apps:android:sha:create <app-id> <SHA-256 with colons> --project pawisdom
firebase apps:android:sha:list <app-id> --project pawisdom             # confirm
```

### App Check with Play Integrity (sideloaded APKs)

Firebase AI Logic requires App Check. Firebase enforced it automatically on 2026-11-02. A project can postpone enforcement only until **2027-01-21**; after that it can't be turned off. Release builds attest with Play Integrity, and nothing in the code needs to change. Jev doesn't use App Check, so it keeps answering either way. The Gemini fallback works in a release build only once these steps are done:

1. **Register the app.** In the Firebase console, go to Security → App Check → **Apps**, choose the Android app, and register **Play Integrity** with the release SHA-256.
2. **Choose the outside-Google-Play settings.** Under the app's advanced Play Integrity settings, set:
   - `PLAY_RECOGNIZED`: **Not required** (only apps published on Google Play can receive it)
   - `LICENSED`: **Not required** (only installs from Google Play can receive it)
   - minimum device integrity: **Device integrity**. On Android 13 and later, apps not installed from Play still receive this label but not the basic or strong ones.
3. **Enable the Play Integrity API.**
   - First, enable it in the project's Google Cloud console: APIs & Services → Enable APIs and services → Play Integrity API → Enable. Android's docs describe this route for apps distributed only outside Google Play. It's free, with 10,000 requests a day.
   - If the release build's fallback is still rejected on your phone, follow Firebase's documented route instead. Create a Google Play Console developer account (one-time US$25). Add the app there without publishing it, then link the Firebase project under Release → App integrity → Play Integrity API → **Link Cloud project**. You must be an Owner of the project.
4. **Test on a real phone.** Emulators don't receive `MEETS_DEVICE_INTEGRITY`. Remove your Jev key in AI settings and enter a line with a comment. The preview must show `via gemini-3.1-flash-lite`.

Leave the token lifetime at its default (1 hour), and leave limited-use tokens off. Phones without Google Play services, or that fail device integrity, can't use the Gemini fallback.

**Debug tokens.** A registered debug token lets any build pass App Check for that project. Keep debug tokens out of `firebase-client.local.json` while building releases. The release check fails if one ends up in an APK. Delete tokens you no longer use under App Check → Apps → ⋮ → **Manage debug tokens**.

**Monitoring.** Leave Firebase AI Logic monitoring off. The app never turns it on.

### Keep a personal project owner-only

A personal build carries its project's client configuration, and anyone with the APK can extract it. These steps make sure that's not enough to use the project:

1. Create your own account first: in the app, or in the console under Authentication → Users → **Add user**.
2. **Turn off sign-up.** Go to Authentication → Settings → **User actions** and clear **Enable create (sign-up)**. This is the project setting `client.permissions.disabledUserSignup`: no client, including the app and the REST API, can create accounts any more. Existing accounts keep signing in, and the console can still add users.
   - If the console offers this setting only after upgrading to Firebase Authentication with Identity Platform, stop and decide first. After the upgrade, a no-cost Spark project is limited to 3,000 daily active users.
3. **Remove stray accounts.** Delete every account except your own under Authentication → Users, including accounts made during testing.
4. **Prune debug tokens** as described above.

In the app, **Create an account** now ends in an error, and the console lists no new user.

## Runtime Firebase connection

A public build carries no Firebase configuration. On first launch it asks its user to connect their own project, either through Google discovery or by choosing a `google-services.json` file. The README covers what users see ([Connect the app](../README.md#connect-the-app)). This section covers what the publisher sets up once, and what each user's project needs.

### Publisher OAuth client

Google discovery needs one Android OAuth client, registered by whoever signs the public APK. Android matches it by package name and signing certificate, so the APK carries no client ID and no secret. Nothing in this section is private configuration, and none of it goes into the repository or the APK.

Do these steps once, in a Google Cloud project you control (the examples use `pawisdom`). They change live settings, so do them yourself or approve each one.

1. **Enable the Firebase Management API.** In the Cloud console, open APIs & Services → Enable APIs and services → **Firebase Management API** → Enable. Discovery calls it with each user's own token. Google counts those requests against this project's quota, because it owns the OAuth client. The API has no charge.
2. **Configure the consent screen.** Open Google Auth Platform (APIs & Services → OAuth consent screen):
   - **Branding:** app name `Pawisdom`, a support email you read, and developer contact details. A logo, home page or privacy policy link makes the app subject to brand verification, so add them only when you're ready for it.
   - **Audience:** user type **External**. While the publishing status is **Testing**, only the listed test users (up to 100) can grant access.
   - **Data access:** add exactly one scope, `https://www.googleapis.com/auth/firebase.readonly`.
3. **Create the Android client.** Under Clients → **Create client**, choose **Android**, enter the package `dev.diskard.pawisdom` and the release certificate's SHA-1. Read the SHA-1 from the keystore:

   ```sh
   keytool -list -v -keystore ~/.config/pawisdom/release/pawisdom-release.jks -alias pawisdom | grep SHA1
   ```

   Debug builds sign with a different key. To try discovery from a debug build, create a second Android client with the debug SHA-1 (`keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android`), and delete it when you're done.

Pawisdom requests the scope only when the user taps **Find my projects with Google**. It asks for no offline access and keeps the access token in memory only. It clears the token from the device's cache when discovery finishes, fails or is cancelled.

### Consent review

`firebase.readonly` grants read access to **every** Firebase project the Google account can open, not only the one the user picks. The consent screen says so, and so does setup. Before the first public release:

1. In Data access, check how the console classifies `firebase.readonly`. If it's marked **sensitive** or **restricted**, submit the app for verification and wait for approval before moving the publishing status to **In production**. Until then, discovery works only for test users, and file import works for everyone.
2. Keep the scope list to that one scope. Adding scopes restarts verification.
3. Tell users how to revoke access: remove Pawisdom under **Third-party apps & services** at [myaccount.google.com/permissions](https://myaccount.google.com/permissions). Google may keep the grant after Pawisdom discards its token, so a later discovery can skip the prompt.

**Check the steps with a test account.** Use a Google account that isn't the owner's, listed as a test user, with access to one prepared test project and nothing else. Install a release build on a real phone signed in to that account, then:

1. Tap **Find my projects with Google**. The consent screen names Pawisdom and read-only Firebase access.
2. The project list shows only the test project. Choose it, confirm the identity and reach the email sign-in.
3. Revoke access at myaccount.google.com/permissions. Disconnect, then try discovery again: Google asks for consent again.
4. Deny consent once: setup explains it and still offers file import.

Record the date, build and outcome in the pull request that enables public releases. Don't commit screenshots of the account or project.

### Prepare a user's project

Each user's project needs, before they connect it:

- an Android app registered with package `dev.diskard.pawisdom`
- the release certificate's SHA-256 on that app, for Play Integrity ([Register the release certificate](#register-the-release-certificate))
- Authentication with **Email/Password** enabled
- a Firestore database with the included rules deployed
- for the Gemini fallback: Firebase AI Logic with the Gemini Developer API, monitoring off, and App Check with Play Integrity ([App Check with Play Integrity](#app-check-with-play-integrity-sideloaded-apks))

Google discovery also needs the user's account to be able to open the project. File import needs only the project's `google-services.json`.

## Deploy Pawisdom on your own infrastructure

Pawisdom never uses a shared backend. To run it yourself:

1. Create a Firebase project. Enable Authentication with **Email/Password**, then create a Firestore database.
2. Deploy the rules: `firebase deploy --only firestore:rules --project <your-project>`.
3. Register an Android app with package `dev.diskard.pawisdom`. Write its client config to `firebase-client.local.json`, as the README describes.
4. Enable Firebase AI Logic with the Gemini Developer API, and leave monitoring off.
5. Create your own release key ([The release key](#the-release-key)), and record its fingerprint in your copy of `android/release-certificate.sha256`.
6. Register the certificate and App Check ([Firebase setup for a release build](#firebase-setup-for-a-release-build)).
7. Build with `tool/build_release.sh personal`, install, and create your account. Then turn sign-up off.
8. Paste your own TypeSafe key in **AI settings** if you want Jev. Without one, the app uses the Gemini fallback.

Your notes, Gemini quota, terms and billing stay in your own project. An APK signed with your key can't update one signed with someone else's key, and the reverse is also true.
