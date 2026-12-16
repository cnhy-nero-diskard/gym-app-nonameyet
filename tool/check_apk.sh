#!/usr/bin/env bash
# Checks a Pawisdom release APK before anyone installs or publishes it:
#   - exactly one signer, matching --cert, PAWISDOM_RELEASE_CERT or
#     android/release-certificate.sha256, and not a debug key
#   - package dev.diskard.pawisdom
#   - no Jev key and no App Check debug token (both modes)
#   - --public: no Firebase client configuration at all
#   - --personal (default): Firebase configuration allowed, reported as a warning
# Secret values are compared, never printed: matches are reported by name and APK entry.
# See docs/release.md.
#
# Usage: tool/check_apk.sh <apk> [--public|--personal] [--cert <sha256>] [--define-file <json>]
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd -P)"
apk=""
mode="personal"
cert=""
define_file="$root/firebase-client.local.json"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --public) mode="public"; shift ;;
    --personal) mode="personal"; shift ;;
    --cert) cert="$2"; shift 2 ;;
    --define-file) define_file="$2"; shift 2 ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    -*) echo "Unknown option: $1" >&2; exit 2 ;;
    *) apk="$1"; shift ;;
  esac
done
if [[ -z "$apk" || ! -f "$apk" ]]; then
  echo "Usage: tool/check_apk.sh <apk> [--public|--personal] [--cert <sha256>] [--define-file <json>]" >&2
  exit 2
fi

normalize() { tr -d ': \n' | tr '[:lower:]' '[:upper:]'; }
# Expected signer: --cert, then PAWISDOM_RELEASE_CERT (e.g. a test key), then the committed file.
cert="${cert:-${PAWISDOM_RELEASE_CERT:-}}"
if [[ -z "$cert" && -f "$root/android/release-certificate.sha256" ]]; then
  cert="$(normalize < "$root/android/release-certificate.sha256")"
fi
cert="$(printf '%s' "$cert" | normalize)"

find_build_tool() {
  local sdk candidate
  for sdk in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" \
    "$(sed -n 's/^sdk\.dir=//p' "$root/android/local.properties" 2>/dev/null)" \
    "$HOME/Library/Android/sdk" "$HOME/Android/Sdk"; do
    [[ -n "$sdk" && -d "$sdk/build-tools" ]] || continue
    candidate="$(find "$sdk/build-tools" -maxdepth 2 -name "$1" -type f | sort -V | tail -n1)"
    if [[ -n "$candidate" ]]; then echo "$candidate"; return 0; fi
  done
  echo "Android build-tools '$1' not found. Set ANDROID_HOME." >&2
  return 1
}
apksigner="$(find_build_tool apksigner)"
aapt2="$(find_build_tool aapt2)"

failures=0
fail() { echo "FAIL  $*"; failures=$((failures + 1)); }
pass() { echo "ok    $*"; }

# Signer. Up to build-tools 36, apksigner prints "Signer #1 certificate DN: ..."; from 37 it
# prints a block per signature scheme, such as "V2 Signer: certificate DN: ...". Read either,
# require every block to name the same certificate, and fail closed when none can be read.
signing="$("$apksigner" verify -v --print-certs "$apk" 2>&1)" || { fail "apksigner could not verify the APK"; printf '%s\n' "$signing" | head -5; }
signer_field() { # field, such as DN: each distinct value once; a source stamp is not a signer
  printf '%s\n' "$signing" | grep -v '^Source Stamp' |
    sed -n -E "s/^[^:]*Signer[^:]*:? certificate $1: //p" | sort -u
}
signers="$(printf '%s\n' "$signing" | sed -n 's/^Number of signers: //p')"
dn="$(signer_field DN)"
actual="$(signer_field 'SHA-256 digest' | tr -d ': ' | tr '[:lower:]' '[:upper:]' | sort -u | sed '/^$/d')"
certificates="$(printf '%s' "$actual" | grep -c . || true)"
if [[ "$signers" != "1" ]]; then
  fail "expected exactly one signer, found ${signers:-none}"
elif [[ -z "$actual" || -z "$dn" ]]; then
  fail "apksigner printed no signer certificate this check can read"
  printf '%s\n' "$signing" | grep 'Signer' | grep -v 'public key' | head -5 | sed 's/^/      /'
elif (( certificates != 1 )); then
  fail "the signature schemes name different certificates: $(printf '%s' "$actual" | paste -sd, -)"
elif [[ "$dn" == *"CN=Android Debug"* ]]; then
  fail "signed with an Android debug certificate ($dn)"
elif [[ -z "$cert" ]]; then
  fail "no expected certificate: pass --cert or commit android/release-certificate.sha256 (actual $actual)"
elif [[ "$actual" != "$cert" ]]; then
  fail "signer does not match the release certificate"
  echo "      expected $cert"
  echo "      actual   $actual"
else
  pass "signed by the release certificate $actual ($dn)"
fi

# Package
package="$("$aapt2" dump packagename "$apk" 2>/dev/null || true)"
if [[ "$package" == "dev.diskard.pawisdom" ]]; then pass "package $package"; else fail "package is '${package:-unknown}', expected dev.diskard.pawisdom"; fi

# Contents: entries are often deflated, so scan the unpacked files rather than the archive.
# Each entry gets its own numbered folder: R8 names resources that differ only in case, such
# as res/9n.9.png and res/9N.9.png, which collide on a case-insensitive file system.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/apk" "$work/needles"
python3 -I -c 'import os, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as apk:
    for index, entry in enumerate(apk.infolist()):
        if not entry.is_dir():
            apk.extract(entry, os.path.join(sys.argv[2], str(index)))' "$apk" "$work/apk"

# Exact local secret values, written to private files so they never reach arguments or output.
json_value() { python3 -I -c 'import json,sys
try: print(json.load(open(sys.argv[1])).get(sys.argv[2], ""))
except Exception: print("")' "$1" "$2"; }
add_needle() { # name, value
  if [[ ${#2} -ge 8 ]]; then printf '%s\n' "$2" > "$work/needles/$1"; fi
}
if [[ -f "$root/local.properties" ]]; then
  add_needle "Jev key (local.properties jev.apiKey)" "$(sed -n 's/^jev\.apiKey=//p' "$root/local.properties" | head -n1 | tr -d '\r')"
fi
if [[ -f "$root/typesafe.local.json" ]]; then
  add_needle "Jev key (typesafe.local.json)" "$(json_value "$root/typesafe.local.json" TYPESAFE_API_KEY)"
fi
if [[ -f "$define_file" ]]; then
  add_needle "App Check debug token ($(basename "$define_file"))" "$(json_value "$define_file" APP_CHECK_DEBUG_TOKEN)"
  add_needle "Firebase API key ($(basename "$define_file"))" "$(json_value "$define_file" FIREBASE_API_KEY)"
  add_needle "Firebase app ID ($(basename "$define_file"))" "$(json_value "$define_file" FIREBASE_APP_ID)"
fi

entries_with() { # grep args...; prints matching APK entries, comma separated
  (cd "$work/apk" && grep -r -l -a "$@" . 2>/dev/null | sed 's|^\./[0-9]*/||' | sort | paste -sd, - | sed 's/,/, /g')
}

firebase_found=""
report() { # kind (secret|firebase), name, entries
  local kind="$1" name="$2" where="$3"
  if [[ -z "$where" ]]; then pass "no $name"; return; fi
  if [[ "$kind" == "firebase" ]]; then
    firebase_found="yes"
    if [[ "$mode" == "public" ]]; then fail "$name found in: $where"; else echo "warn  $name found in: $where"; fi
  else
    fail "$name found in: $where"
  fi
}

report firebase "Google API key pattern (AIza…)" "$(entries_with -E 'AIza[0-9A-Za-z_-]{35}')"
report firebase "Firebase Android app ID pattern" "$(entries_with -E '1:[0-9]{10,}:android:[0-9a-f]{16,}')"
for needle in "$work/needles"/*; do
  [[ -e "$needle" ]] || continue
  name="$(basename "$needle")"
  case "$name" in
    Firebase*) report firebase "$name" "$(entries_with -F -f "$needle")" ;;
    *) report secret "$name" "$(entries_with -F -f "$needle")" ;;
  esac
done
[[ -f "$root/local.properties" || -f "$root/typesafe.local.json" ]] || echo "note  no local Jev key file to compare against"

echo
if (( failures > 0 )); then
  echo "$failures check(s) failed for $apk ($mode)."
  exit 1
fi
if [[ "$mode" == "personal" && -n "$firebase_found" ]]; then
  echo "PERSONAL BUILD: it carries a Firebase project's client configuration."
  echo "Install it only on your own devices. Never publish or share it."
else
  echo "All checks passed for $apk ($mode)."
fi
