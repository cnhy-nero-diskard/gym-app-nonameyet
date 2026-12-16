#!/usr/bin/env bash
# Smoke-tests a public release APK before it is published:
#   1. the public gate: tool/check_apk.sh --public must pass. A personal build, or any APK with
#      Firebase configuration, a Jev key, a debug token or another signer, stops here, before
#      a device is touched.
#   2. a fresh install reaches setup without owner configuration: it shows "Connect Firebase"
#      with file import, and neither sign-in nor the migration gate.
#   3. Android reports the version code the file name promises.
# It uninstalls dev.diskard.pawisdom first, which clears the app's data, so it runs only on an
# emulator. The release workflow runs it on a new one; ANDROID_SERIAL picks the device.
# check_apk.sh expects the signer in android/release-certificate.sha256 or
# PAWISDOM_RELEASE_CERT. See docs/release.md.
#
# Usage: tool/smoke_public_apk.sh <pawisdom-<version>+<code>-public.apk>
set -uo pipefail

apk="${1:-}"
if [[ -z "$apk" || ! -f "$apk" ]]; then
  sed -n '2,15p' "$0" >&2
  exit 2
fi
apk="$(cd "$(dirname "$apk")" && pwd -P)/$(basename "$apk")"
name="$(basename "$apk")"
if [[ ! "$name" =~ ^pawisdom-([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)-public\.apk$ ]]; then
  echo "$name is not named like a public release APK: pawisdom-<version>+<code>-public.apk." >&2
  exit 1
fi
code="${BASH_REMATCH[2]}"

tool="$(cd "$(dirname "$0")" && pwd -P)"
echo "== Public gate"
if ! "$tool/check_apk.sh" "$apk" --public; then
  echo "The public gate refused $name: it can't be published." >&2
  exit 1
fi

echo
echo "== Fresh start"
# shellcheck source=tool/device_checks.sh
source "$tool/device_checks.sh"
if [[ "$(dev shell getprop ro.kernel.qemu | tr -d '\r')" != 1 &&
  "$(dev shell getprop ro.boot.qemu | tr -d '\r')" != 1 ]]; then
  echo "$serial is not an emulator. This check uninstalls Pawisdom and its data, so it runs only on an emulator." >&2
  exit 1
fi
dev uninstall "$pkg" >/dev/null 2>&1 || true
if ! dev install "$apk" >/dev/null; then
  echo "$name didn't install on $serial." >&2
  exit 1
fi
launch
if wait_text 'Connect Firebase' 180; then
  pass "a fresh install reaches setup"
  if [[ -n "$(find_text 'Choose google-services.json')" ]]; then
    pass "setup offers file import"
  else
    fail "setup doesn't offer file import"
  fi
  for other in 'Sign in' 'Start the move' 'Open journal'; do
    if [[ -n "$(find_text "$other")" ]]; then fail "a fresh install shows '$other'"; fi
  done
fi
if [[ -z "$(pid)" ]]; then fail "Pawisdom isn't running after launch"; fi
installed="$(dev shell dumpsys package "$pkg" | tr -d '\r' | sed -n 's/.*versionCode=\([0-9]*\).*/\1/p' | head -n1)"
if [[ "$installed" == "$code" ]]; then
  pass "Android reports version code $code"
else
  fail "Android reports version code '${installed:-none}', expected $code"
fi
dev uninstall "$pkg" >/dev/null 2>&1 || true

echo
if (( failures > 0 )); then
  echo "$failures smoke check(s) failed for $name."
  exit 1
fi
echo "Smoke checks passed for $name."
