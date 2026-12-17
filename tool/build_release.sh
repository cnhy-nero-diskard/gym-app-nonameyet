#!/usr/bin/env bash
# Builds a signed Pawisdom release APK, checks it with tool/check_apk.sh, and copies it to
# build/release/pawisdom-<version>+<code>-<mode>.apk with a .sha256 file.
#
#   personal  Uses firebase-client.local.json (or PAWISDOM_DEFINE_FILE). The APK carries
#             that Firebase project's client config: install it only on your own devices.
#             Its version code must exceed android/personal-high-water-mark.
#   public    Uses no Firebase config. Publishing waits for the runtime Firebase connection.
#
# Extra arguments go to `flutter build apk --release`, e.g. --build-name 0.2.0 --build-number 2.
# Signing comes from android/key.properties or PAWISDOM_KEY_PROPERTIES, and the check expects
# android/release-certificate.sha256 (or PAWISDOM_RELEASE_CERT). See docs/release.md.
#
# When Gradle can't download from the network, such as a 429 from Maven Central, the build waits
# and runs again. PAWISDOM_NETWORK_RETRY_WAITS lists the seconds to wait before each further
# attempt: "120 300" by default, empty for none.
#
# Usage: tool/build_release.sh personal|public [flutter build args...]
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$root"
mark_file="android/personal-high-water-mark"

# The highest version code ever issued to a personal, bridge or repair build.
personal_mark() {
  local mark
  mark="$(grep -v '^[[:space:]]*#' "$mark_file" 2>/dev/null | tr -d '[:space:]')"
  if [[ ! "$mark" =~ ^[0-9]+$ ]]; then
    echo "Could not read the personal high-water mark from $mark_file." >&2
    exit 1
  fi
  printf '%s' "$mark"
}

# The version code the build will carry: --build-number if given, else pubspec.yaml's.
requested_code() {
  local code="" previous="" arg
  for arg in "$@"; do
    if [[ "$previous" == "--build-number" ]]; then code="$arg"; fi
    if [[ "$arg" == --build-number=* ]]; then code="${arg#--build-number=}"; fi
    previous="$arg"
  done
  if [[ -z "$code" ]]; then
    code="$(sed -n 's/^version:[[:space:]]*[^+[:space:]]*+\([0-9][0-9]*\).*/\1/p' pubspec.yaml)"
  fi
  printf '%s' "$code"
}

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
    mark="$(personal_mark)"
    code="$(requested_code "$@")"
    if [[ ! "$code" =~ ^[0-9]+$ ]]; then
      echo "Pass the version code with --build-number, or set it in pubspec.yaml's version." >&2
      exit 1
    fi
    if (( code <= mark )); then
      echo "Version code $code is at or below the personal high-water mark $mark in $mark_file." >&2
      echo "A personal build needs a code above every code ever issued: pass --build-number $((mark + 1)) or higher." >&2
      exit 1
    fi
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
    sed -n '2,18p' "$0" >&2
    exit 2
    ;;
esac

# Flutter retries a Gradle network error once, after 100 ms. A rate limit from Maven Central
# outlasts that, so wait longer and build again, and only for a network error.
waits="${PAWISDOM_NETWORK_RETRY_WAITS-120 300}"
if [[ ! "$waits" =~ ^[[:space:]]*([0-9]+[[:space:]]*)*$ ]]; then
  echo "PAWISDOM_NETWORK_RETRY_WAITS must list whole seconds, such as \"120 300\"." >&2
  exit 2
fi
read -r -a waits <<< "$waits" || true
log="$(mktemp "${TMPDIR:-/tmp}/pawisdom-build.XXXXXX")"
trap 'rm -f "$log"' EXIT

apk="build/app/outputs/flutter-apk/app-release.apk"
attempt=0
while :; do
  rm -f "$apk"
  status=0
  flutter build apk --release ${defines[@]+"${defines[@]}"} "$@" 2>&1 | tee "$log" || status=$?
  (( status != 0 )) || break
  # Flutter's summary of a Gradle download failure, or Gradle's own line for a rate limit.
  if (( attempt >= ${#waits[@]} )) ||
    ! grep -q -F -e 'Gradle threw an error while downloading artifacts from the network.' \
      -e 'Received status code 429' "$log"; then
    exit "$status"
  fi
  pause="${waits[$attempt]}"
  attempt=$((attempt + 1))
  echo
  echo "Gradle couldn't download from the network. Building again in ${pause}s (retry $attempt of ${#waits[@]})." >&2
  sleep "$pause"
done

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
  if (( version_code <= mark )); then
    echo "The APK carries version code $version_code, at or below the high-water mark $mark. Don't install it." >&2
    exit 1
  fi
  echo "Personal build: install it with 'adb install' on your own devices only. Never publish it."
  echo "Before installing it, raise $mark_file to $version_code on main."
fi
