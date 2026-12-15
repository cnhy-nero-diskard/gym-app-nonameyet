#!/usr/bin/env bash
# Builds a signed Pawisdom release APK, checks it with tool/check_apk.sh, and copies it to
# build/release/pawisdom-<version>+<code>-<mode>.apk with a .sha256 file.
#
#   personal  Uses firebase-client.local.json (or PAWISDOM_DEFINE_FILE). The APK carries
#             that Firebase project's client config: install it only on your own devices.
#   public    Uses no Firebase config. Publishing waits for the runtime Firebase connection.
#
# Extra arguments go to `flutter build apk --release`, e.g. --build-name 0.2.0 --build-number 2.
# Signing comes from android/key.properties or PAWISDOM_KEY_PROPERTIES, and the check expects
# android/release-certificate.sha256 (or PAWISDOM_RELEASE_CERT). See docs/release.md.
#
# Usage: tool/build_release.sh personal|public [flutter build args...]
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$root"
mode="${1:-}"
shift || true
case "$mode" in
  personal)
    define_file="${PAWISDOM_DEFINE_FILE:-$root/firebase-client.local.json}"
    if [[ ! -f "$define_file" ]]; then
      echo "A personal build needs your Firebase client config at $define_file (see README)." >&2
      exit 1
    fi
    defines=(--dart-define-from-file="$define_file")
    check=(--personal --define-file "$define_file")
    ;;
  public)
    for arg in "$@"; do
      if [[ "$arg" == --dart-define* ]]; then
        echo "A public build takes no Dart defines: it must carry no Firebase config or keys." >&2
        exit 1
      fi
    done
    defines=()
    check=(--public)
    ;;
  *)
    sed -n '2,13p' "$0" >&2
    exit 2
    ;;
esac

apk="build/app/outputs/flutter-apk/app-release.apk"
rm -f "$apk"
flutter build apk --release ${defines[@]+"${defines[@]}"} "$@"

tool/check_apk.sh "$apk" "${check[@]}"

# Name the copy after the version the APK actually carries.
aapt2="$(find "${ANDROID_HOME:-$HOME/Library/Android/sdk}/build-tools" -maxdepth 2 -name aapt2 -type f | sort -V | tail -n1)"
badging="$("$aapt2" dump badging "$apk")"
badging="${badging%%$'\n'*}" # first line only; piping into head would SIGPIPE aapt2 under pipefail
version_name="$(printf '%s' "$badging" | sed -n "s/.*versionName='\([^']*\)'.*/\1/p")"
version_code="$(printf '%s' "$badging" | sed -n "s/.*versionCode='\([^']*\)'.*/\1/p")"
mkdir -p build/release
name="pawisdom-${version_name}+${version_code}-${mode}.apk"
cp "$apk" "build/release/$name"
(cd build/release && shasum -a 256 "$name" > "$name.sha256")
echo
echo "Release APK: build/release/$name"
echo "Checksum:    build/release/$name.sha256"
if [[ "$mode" == "personal" ]]; then
  echo "Personal build: install it with 'adb install' on your own devices only. Never publish it."
fi
