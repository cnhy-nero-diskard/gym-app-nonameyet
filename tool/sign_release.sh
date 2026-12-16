#!/usr/bin/env bash
# Builds a stable release's signed public APK in the release workflow's signing job:
#   1. restores the release key from the release environment's secrets into a private folder
#      under RUNNER_TEMP, and points PAWISDOM_KEY_PROPERTIES at it
#   2. runs tool/build_release.sh public with the tag's version and the reviewed version code;
#      it checks the APK and names it after the version the APK carries
#   3. removes the signing folder on every exit, including a failed build
#   4. copies only the checked pair into <out-dir>, which must not exist yet:
#      pawisdom-<version>+<code>-public.apk and its .apk.sha256. It appends digest=<sha256>
#      and apk=<file name> to <outputs-file>, such as $GITHUB_OUTPUT.
# The secrets come from PAWISDOM_KEYSTORE_BASE64, PAWISDOM_STORE_PASSWORD, PAWISDOM_KEY_ALIAS
# and PAWISDOM_KEY_PASSWORD. The build never sees them as variables, and nothing prints them.
# See docs/release.md.
#
# Usage: tool/sign_release.sh <version> <code> <out-dir> [<outputs-file>]
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd -P)"
usage() { sed -n '2,15p' "$0" >&2; exit 2; }
version="${1:-}"
code="${2:-}"
out="${3:-}"
outputs="${4:-}"
[[ "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || usage
if [[ ! "$code" =~ ^[1-9][0-9]{0,9}$ ]] || (( code > 2100000000 )); then usage; fi
[[ -n "$out" ]] || usage
if [[ -e "$out" ]]; then
  echo "$out already exists: the release assets need a new, empty folder." >&2
  exit 1
fi

secrets=(PAWISDOM_KEYSTORE_BASE64 PAWISDOM_STORE_PASSWORD PAWISDOM_KEY_ALIAS PAWISDOM_KEY_PASSWORD)
for name in "${secrets[@]}"; do
  if [[ -z "${!name:-}" ]]; then
    echo "$name is not set: the release environment provides the signing secrets." >&2
    exit 1
  fi
done
# key.properties can't hold these, and create_release_key.sh never makes them.
for name in PAWISDOM_STORE_PASSWORD PAWISDOM_KEY_ALIAS PAWISDOM_KEY_PASSWORD; do
  value="${!name}"
  if [[ "$value" == *\\* || "$value" == *$'\n'* || "$value" != "${value#[[:space:]]}" || "$value" != "${value%[[:space:]]}" ]]; then
    echo "$name has a backslash, a line break or leading or trailing spaces." >&2
    exit 1
  fi
done

umask 077
signing="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/pawisdom-signing.XXXXXX")"
built=""
cleanup() {
  # A Gradle daemon would keep the signing configuration it read.
  if [[ -n "$built" && -x "$root/android/gradlew" ]]; then
    (cd "$root/android" && ./gradlew --stop -q) >/dev/null 2>&1 || true
  fi
  rm -rf "$signing"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

python3 -I -c 'import base64, os, sys
data = base64.b64decode("".join(os.environ["PAWISDOM_KEYSTORE_BASE64"].split()), validate=True)
open(sys.argv[1], "wb").write(data)' "$signing/release.jks" 2>/dev/null || {
  echo "PAWISDOM_KEYSTORE_BASE64 is not valid base64." >&2
  exit 1
}
if [[ ! -s "$signing/release.jks" ]]; then
  echo "PAWISDOM_KEYSTORE_BASE64 decodes to an empty keystore." >&2
  exit 1
fi
# A relative storeFile resolves against this file's folder (android/app/build.gradle.kts).
{
  echo "storeFile=release.jks"
  printf 'storePassword=%s\n' "$PAWISDOM_STORE_PASSWORD"
  printf 'keyAlias=%s\n' "$PAWISDOM_KEY_ALIAS"
  printf 'keyPassword=%s\n' "$PAWISDOM_KEY_PASSWORD"
} > "$signing/key.properties"
unset "${secrets[@]}"
export PAWISDOM_KEY_PROPERTIES="$signing/key.properties"

name="pawisdom-${version}+${code}-public.apk"
apk="$root/build/release/$name"
rm -f "$apk" "$apk.sha256"
built="yes"
"$root/tool/build_release.sh" public --build-name "$version" --build-number "$code"

# build_release.sh names the APK after the version and code it carries, so a mismatch leaves
# no file with the expected name.
if [[ ! -f "$apk" || ! -f "$apk.sha256" ]]; then
  echo "The build didn't produce $name and its .sha256: the APK carries another version." >&2
  exit 1
fi
digest="$(shasum -a 256 "$apk" | cut -d ' ' -f 1)"
if [[ "$(cat "$apk.sha256")" != "$digest  $name" ]]; then
  echo "$name.sha256 doesn't match the APK." >&2
  exit 1
fi

mkdir -p "$out"
cp "$apk" "$apk.sha256" "$out/"
listing="$(cd "$out" && find . -mindepth 1 -maxdepth 1 | sed 's|^\./||' | sort | paste -sd ' ' -)"
if [[ "$listing" != "$name $name.sha256" ]]; then
  echo "Unexpected release assets in $out: $listing" >&2
  exit 1
fi
if [[ -n "$outputs" ]]; then
  printf 'digest=%s\napk=%s\n' "$digest" "$name" >> "$outputs"
fi
echo
echo "Release assets: $out/$name and $name.sha256"
echo "SHA-256:        $digest"
