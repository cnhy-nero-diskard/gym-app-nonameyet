# Shared helpers for the host-driven Android checks in tool/test_*_device.sh. Source it from
# the repository root; it picks the device (ANDROID_SERIAL, or the first attached) and
# expects the Auth and Firestore emulators on this machine's ports 9099 and 8080.
#
# Software rendering makes the timing these checks rely on unreliable, so they refuse an
# emulator rendering with SwiftShader. Cold-boot it on the host GPU instead:
#   emulator -avd <avd> -no-snapshot -gpu host -feature GuestAngle
# PAWISDOM_ALLOW_SOFTWARE_GPU=1 accepts a software renderer anyway.
# shellcheck shell=bash
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$root"
pkg=dev.diskard.pawisdom
serial="${ANDROID_SERIAL:-$(adb devices | awk 'NR > 1 && $2 == "device" { print $1; exit }')}"
[[ -n "$serial" ]] || { echo "No Android device attached." >&2; exit 1; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
dev() { adb -s "$serial" "$@"; }

# SurfaceFlinger's renderer fields: a GLES line, or the Vulkan RenderEngine's name with GuestAngle.
renderer="$(dev shell dumpsys SurfaceFlinger 2>/dev/null | tr -d '\r' | grep -E 'GLES:|RE Vulkan|^[[:space:]]*Name: ')"
if grep -qiE 'swiftshader|lavapipe|llvmpipe|swangle' <<<"$renderer" && [[ "${PAWISDOM_ALLOW_SOFTWARE_GPU:-0}" != 1 ]]; then
  echo "$serial renders in software:" >&2
  echo "$renderer" >&2
  echo "Restart it with -no-snapshot -gpu host -feature GuestAngle, or set PAWISDOM_ALLOW_SOFTWARE_GPU=1." >&2
  exit 3
fi
echo "Renderer on $serial: $(grep -E 'GLES:|Name: ' <<<"$renderer" | head -1 | sed 's/^[[:space:]]*//')"

failures=0
run="$(date +%s)" # unique accounts, in case the emulators kept earlier ones
fail() { echo "FAIL  $*"; failures=$((failures + 1)); }
pass() { echo "ok    $*"; }


# Demo projects. The values only have the right shape; the emulators accept any key.
config() { # a|b|legacy
  python3 -I -c 'import json,sys
key = sys.argv[1]
if key == "legacy":
  print(json.dumps({"projectId": "demo-fitness-journal", "projectNumber": "123456789",
    "appId": "1:123456789:android:abcdef", "apiKey": "AIza" + "D" * 35}))
else:
  n = {"a": "111111111111", "b": "222222222222"}[key]
  print(json.dumps({"projectId": "demo-pawisdom-" + key, "projectNumber": n,
    "appId": "1:%s:android:%s" % (n, (key * 4 + n[:4]) * 2),
    "apiKey": "AIza" + key.upper() * 35}))' "$1"
}
seed() { # phase a|b|- [importedCompiled] [persistenceSafe] [journalOpened]
  local body
  if [[ "$2" == "-" ]]; then
    body="{\"version\":1,\"phase\":\"$1\",\"importedCompiled\":${3:-false},\"persistenceSafetyEstablished\":${4:-true},\"journalOpened\":${5:-false}}"
  else
    body="{\"version\":1,\"phase\":\"$1\",\"config\":$(config "$2"),\"importedCompiled\":${3:-false},\"persistenceSafetyEstablished\":${4:-true},\"journalOpened\":${5:-false}}"
  fi
  dev shell "run-as $pkg sh -c 'mkdir -p no_backup && echo $(printf '%s' "$body" | base64 | tr -d '\n') | base64 -d > no_backup/connection.json'"
}
seed_legacy() { # phase a|b|- [importedCompiled]
  local body
  if [[ "$2" == "-" ]]; then
    body="{\"version\":1,\"phase\":\"$1\",\"importedCompiled\":${3:-false}}"
  else
    body="{\"version\":1,\"phase\":\"$1\",\"config\":$(config "$2"),\"importedCompiled\":${3:-false}}"
  fi
  dev shell "run-as $pkg sh -c 'mkdir -p no_backup && echo $(printf '%s' "$body" | base64 | tr -d '\n') | base64 -d > no_backup/connection.json'"
}
phase() { # prints "<phase> <projectId or ->"
  dev exec-out run-as "$pkg" cat no_backup/connection.json 2>/dev/null | python3 -I -c 'import json,sys
try:
  r = json.load(sys.stdin); print(r["phase"], r.get("config", {}).get("projectId", "-"))
except Exception: print("none -")'
}
# The next process to reach step $1 dies there; "fail:<step>" makes the step fail instead.
fault() { dev shell "run-as $pkg sh -c 'mkdir -p no_backup && echo \"$1\" > no_backup/connection.fault'"; }
reset() { dev shell am force-stop "$pkg"; dev shell pm clear "$pkg" >/dev/null; }
stop() { dev shell am force-stop "$pkg"; }
launch() { dev logcat -c; dev shell am start -n "$pkg/.MainActivity" >/dev/null; }
pid() { dev shell pidof "$pkg" 2>/dev/null | tr -d '\r' || true; }
logs() { dev logcat -d -s flutter:I | grep -o 'pawisdom-connection: .*' || true; }

# Waits for a log line from the app, then prints every connection line so far.
wait_log() { # regex [seconds]
  if ! timeout "${2:-90}" adb -s "$serial" logcat -s flutter:I -m 1 -e "pawisdom-connection: $1" >/dev/null; then
    fail "no '$1' in the app log"
    return 1
  fi
}

ui() { dev shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 && dev exec-out cat /sdcard/ui.xml > "$work/ui.xml"; }
# Prints the centre of the first node whose text, description or hint is exactly $1.
find_text() {
  python3 -I - "$work/ui.xml" "$1" <<'PY'
import re, sys, html
xml, want = open(sys.argv[1]).read(), sys.argv[2]
for node in re.findall(r'<node [^>]*>', xml):
    attrs = dict(re.findall(r'([\w-]+)="([^"]*)"', node))
    labels = (attrs.get('text', ''), attrs.get('content-desc', ''), attrs.get('hint', ''))
    if want in map(html.unescape, labels):
        x1, y1, x2, y2 = map(int, re.findall(r'\d+', attrs['bounds']))
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PY
}
wait_text() { # text [seconds]
  local end=$((SECONDS + ${2:-60}))
  while (( SECONDS < end )); do
    ui && [[ -n "$(find_text "$1")" ]] && return 0
  done
  fail "'$1' never appeared"
  return 1
}
tap() {
  wait_text "$1" || return 1
  # shellcheck disable=SC2046
  dev shell input tap $(find_text "$1")
}
# Types one character at a time: fast `input text` drops characters on emulators.
type_into() { # field text
  tap "$1" || return 1
  local i c
  for (( i = 0; i < ${#2}; i++ )); do
    c="${2:i:1}"
    if [[ "$c" == ' ' ]]; then dev shell input keyevent 62; else dev shell input text "$c"; fi
  done
}

expect_phase() { # expected description
  local actual
  actual="$(phase)"
  if [[ "$actual" == "$1" ]]; then pass "$2: record is $1"; else fail "$2: record is '$actual', expected '$1'"; fi
}
# Every project a process bound since the log was cleared.
expect_bound_only() { # project description
  local bound
  bound="$(logs | sed -n 's/^pawisdom-connection: connect:bound //p' | sort -u | tr '\n' ' ')"
  if [[ "$bound" == "$1 " ]]; then pass "$2: bound only $1"; else fail "$2: bound '${bound}', expected only $1"; fi
}
expect_no_persistence() { # project description
  if dev shell run-as "$pkg" ls databases 2>/dev/null | grep -q "$1"; then
    fail "$2: Firestore persistence for $1 remains"
  else
    pass "$2: no Firestore persistence for $1"
  fi
}
expect_persistence() { # project description
  if dev shell run-as "$pkg" ls databases 2>/dev/null | grep -q "$1"; then
    pass "$2: Firestore persistence for $1 remains"
  else
    fail "$2: Firestore persistence for $1 was not retained"
  fi
}

disconnect_from_sign_in() {
  tap 'Use a different project' && tap 'Disconnect'
}
# After a disconnect: a restart into cleanup, another restart, then setup.
expect_setup_after_disconnect() { # project description
  wait_text 'Connect Firebase' 90 || return 0
  expect_phase 'disconnected -' "$2"
  expect_no_persistence "$1" "$2"
}
open_project() { # a|b
  stop
  seed connected "$1"
  launch
  wait_log "ready demo-pawisdom-$1"
}
create_account() { # email
  tap 'Create an account'
  type_into 'Email' "$1"
  type_into 'Password' 'demo-password-1'
  dev shell input keyevent 4 # hide the keyboard
  tap 'Create account'
  wait_text 'Today'
}
sign_in() { # email
  type_into 'Email' "$1"
  type_into 'Password' 'demo-password-1'
  dev shell input keyevent 4
  tap 'Sign in'
  wait_text 'Today'
}

set_rest_duration() { # seconds
  tap 'Rest duration' || return 1
  tap 'Seconds (1–3600)' || return 1
  dev shell input keyevent 123 # end of the field
  for _ in 1 2 3 4; do dev shell input keyevent 67; done
  dev shell input text "$1"
  tap 'Save'
}

# The emulators' REST APIs, as an admin. Values only ever go to localhost.
emulator() { # method path [json]
  curl -sS -X "$1" "http://127.0.0.1:${2}" -H 'Authorization: Bearer owner' \
    -H 'Content-Type: application/json' ${3:+--data-binary "$3"}
}
create_user() { # project uid email
  emulator POST "9099/identitytoolkit.googleapis.com/v1/projects/$1/accounts" \
    "{\"localId\":\"$2\",\"email\":\"$3\",\"password\":\"demo-password-1\"}" >/dev/null
}
uid_of() { # project email
  emulator POST "9099/identitytoolkit.googleapis.com/v1/projects/$1/accounts:lookup" \
    "{\"email\":[\"$2\"]}" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["users"][0]["localId"])'
}
document() { # project path: prints the document's JSON, or nothing
  emulator GET "8080/v1/projects/$1/databases/(default)/documents/$2" | grep -v '"error"' || true
}
set_document() { # project path json-fields
  emulator PATCH "8080/v1/projects/$1/databases/(default)/documents/$2" "{\"fields\":$3}" >/dev/null
}

# Native preferences, as "<key>=<value>" lines.
prefs() { # file
  dev exec-out run-as "$pkg" cat "shared_prefs/$1.xml" 2>/dev/null | python3 -I -c '
import sys, xml.etree.ElementTree as ET
data = sys.stdin.read()
if data.strip():
    for node in ET.fromstring(data):
        print("%s=%s" % (node.get("name"), node.get("value", node.text or "")))'
}
# Adds one integer preference while the app is stopped.
put_int_pref() { # file key value
  local xml
  xml="$(dev exec-out run-as "$pkg" cat "shared_prefs/$1.xml" 2>/dev/null)"
  xml="$(printf '%s' "${xml:-<map></map>}" | python3 -I -c '
import sys, xml.etree.ElementTree as ET
root = ET.fromstring(sys.stdin.read())
ET.SubElement(root, "int", name=sys.argv[1], value=sys.argv[2])
sys.stdout.write("<?xml version=\x271.0\x27 encoding=\x27utf-8\x27 standalone=\x27yes\x27 ?>\n" + ET.tostring(root, encoding="unicode"))' "$2" "$3")"
  dev shell "run-as $pkg sh -c 'mkdir -p shared_prefs && echo $(printf '%s' "$xml" | base64 | tr -d '\n') | base64 -d > shared_prefs/$1.xml'"
}

# A checksum of the app's Firebase persistence and preferences.
storage_sum() {
  dev exec-out "run-as $pkg sh -c 'find databases shared_prefs -type f 2>/dev/null | sort | xargs cat 2>/dev/null'" |
    shasum | cut -c1-16
}
snapshot() { # file: saves the app's databases, preferences and record
  dev exec-out run-as "$pkg" tar cf - databases shared_prefs no_backup 2>/dev/null > "$1"
}
restore() { # file
  stop
  dev shell "run-as $pkg rm -rf databases shared_prefs no_backup"
  dev exec-in run-as "$pkg" tar xf - < "$1"
}

# Airplane mode takes a few seconds to cut or restore the route to the emulators.
host_reachable() { dev shell "ping -c1 -W2 ${EMULATOR_HOST:-10.0.2.2} >/dev/null 2>&1 && echo yes" | grep -q yes; }
offline() {
  dev shell cmd connectivity airplane-mode enable
  for _ in $(seq 30); do host_reachable || return 0; sleep 1; done
  fail 'airplane mode left the emulators reachable'
}
online() {
  dev shell cmd connectivity airplane-mode disable
  for _ in $(seq 60); do host_reachable && return 0; sleep 1; done
  fail 'the emulators stayed unreachable after airplane mode'
}

finish() {
  stop
  echo
  if (( failures > 0 )); then
    echo "$failures check(s) failed."
    exit 1
  fi
  echo "All checks passed."
}
