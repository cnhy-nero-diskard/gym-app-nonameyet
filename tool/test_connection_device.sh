#!/usr/bin/env bash
# Android checks for the runtime Firebase connection that need real process restarts:
#   - switching A → B → A, each in a fresh process, with accounts and data kept apart
#   - a failed setup, then a different project
#   - a repaired connection, then a different project
#   - process death at every disconnect and cleanup step and phase write
#
# It installs a debug build whose saved-record connections use the Auth and Firestore
# emulators, which serve two demo projects. It clears the app's data on the device, so use
# an emulator. Run it from the repository root:
#
#   firebase emulators:exec --project demo-fitness-journal --only auth,firestore \
#     'bash tool/test_connection_device.sh'
#
# ANDROID_SERIAL picks the device; EMULATOR_HOST overrides 10.0.2.2.
set -uo pipefail
source "$(dirname "$0")/device_checks.sh"

flutter build apk --debug --dart-define=CONNECTION_EMULATOR_HOST="${EMULATOR_HOST:-10.0.2.2}" || exit 1
dev install -r build/app/outputs/flutter-apk/app-debug.apk >/dev/null || exit 1

echo "== A → B → A, each project in a fresh process"
reset
open_project a
expect_bound_only demo-pawisdom-a 'A'
create_account "owner-a-$run@example.com"
type_into 'Workout note' 'Row 10kg 12rps'
dev shell input keyevent 4
first="$(pid)"
tap 'Disconnect project' && tap 'Disconnect'
expect_setup_after_disconnect demo-pawisdom-a 'A disconnected'
[[ "$(pid)" != "$first" ]] && pass 'setup runs in a fresh process' || fail 'setup reused the journal process'
open_project b
expect_bound_only demo-pawisdom-b 'B'
wait_text 'Use a different project' && pass 'B starts signed out'
create_account "owner-b-$run@example.com"
ui
if [[ -z "$(find_text 'Row 10kg 12rps')" ]]; then pass "B shows none of A's journal"; else fail "B shows A's note"; fi
second="$(pid)"
tap 'Disconnect project' && tap 'Disconnect'
expect_setup_after_disconnect demo-pawisdom-b 'B disconnected'
open_project a
expect_bound_only demo-pawisdom-a 'A again'
[[ "$(pid)" != "$second" ]] && pass 'A again runs in a fresh process' || fail 'A reused B'"'"'s process'
wait_text 'Use a different project' && pass 'A starts signed out after its disconnect'
sign_in "owner-a-$run@example.com"
wait_text 'Row 10kg 12rps' && pass "A's journal comes back from its own project"

echo "== A failed setup, then B"
reset
seed connected a
fault 'fail:connect:app-check'
launch
wait_text 'Could not connect to demo-pawisdom-a' && pass 'A failed after initializing Firebase'
tap 'Use a different project' && tap 'Disconnect'
expect_setup_after_disconnect demo-pawisdom-a 'failed setup'
open_project b
expect_bound_only demo-pawisdom-b 'B after a failed setup'

echo "== A repaired, then B"
reset
seed connected a
fault 'fail:connect:app-check'
launch
wait_text 'Could not connect to demo-pawisdom-a'
tap 'Retry'
wait_log 'ready demo-pawisdom-a' && pass 'retry repairs A in the same process'
disconnect_from_sign_in
expect_setup_after_disconnect demo-pawisdom-a 'repair'
open_project b
expect_bound_only demo-pawisdom-b 'B after a repair'

for step in 'replace disconnecting' 'disconnect:saved' 'cleanup:initialized' \
  'cleanup:persistence-cleared' 'cleanup:signed-out' 'cleanup:local-state-cleared' \
  'replace disconnected' 'cleanup:saved'; do
  echo "== process death at $step"
  reset
  open_project a
  fault "$step"
  dev logcat -c
  disconnect_from_sign_in
  wait_log "killed at $step" || continue
  if [[ -n "$(pid)" ]]; then stop; fi
  launch
  if [[ "$step" == 'replace disconnecting' ]]; then
    # The disconnecting write never landed: A is still connected, and disconnect can rerun.
    wait_log 'ready demo-pawisdom-a'
    expect_phase 'connected demo-pawisdom-a' "$step"
    disconnect_from_sign_in
  fi
  expect_setup_after_disconnect demo-pawisdom-a "$step"
  if logs | grep -q '^pawisdom-connection: ready' && [[ "$step" != 'replace disconnecting' ]]; then
    fail "$step: a journal opened before cleanup finished"
  fi
  if [[ "$step" == 'cleanup:saved' ]]; then
    # The disconnected phase was saved: setup opens without starting Firebase.
    if logs | grep -q 'connect:bound'; then fail "$step: setup started Firebase"; else pass "$step: setup opens without Firebase"; fi
  else
    expect_bound_only demo-pawisdom-a "$step resumed"
  fi
done


finish
