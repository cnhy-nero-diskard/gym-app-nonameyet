#!/usr/bin/env bash
# Android checks for moving a personal build's installation to a saved connection:
#   - a transition build carrying an offline draft, interrupted while it waits to sync
#   - a legacy signed-out offline queue recovered only after a real A → B → A switch
#   - a public upgrade over it: the migration gate, with the data unread and intact
#   - a repair build installed over the public one, finishing the move without uninstalling
#   - the return to public by direct installation, with the project and journal kept
#   - a skipped transition build: personal build, then public, then a repair build
#   - process death at every migration step and phase write
#   - an explicit disconnect that never imports again, then the same UID in another project
#
# The personal build is origin/main from before runtime configuration, in emulator mode. The
# transition and repair builds carry the same project's values, so they adopt its data. All
# builds are debug builds with the version codes the owner would issue: personal 3, transition
# 4, public 10, repair 11 and public 12. It uninstalls the app, so use an emulator. Run it
# from the repository root:
#
#   firebase emulators:exec --project demo-fitness-journal --only auth,firestore \
#     'bash tool/test_migration_device.sh'
#
# ANDROID_SERIAL picks the device; EMULATOR_HOST overrides 10.0.2.2.
set -uo pipefail
source "$(dirname "$0")/device_checks.sh"

host="${EMULATOR_HOST:-10.0.2.2}"
project=demo-fitness-journal
trap 'online >/dev/null 2>&1; rm -rf "$work"' EXIT

echo "== building"
mkdir "$work/legacy"
git archive origin/main | tar -x -C "$work/legacy"
(cd "$work/legacy" && flutter build apk --debug --build-number 3 \
  --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=EMULATOR_HOST="$host") || exit 1
cp "$work/legacy/build/app/outputs/flutter-apk/app-debug.apk" "$work/personal.apk"
# The emulators' demo project, as a personal build's compiled values.
cat > "$work/compiled.json" <<EOF
{"FIREBASE_PROJECT_ID": "$project", "FIREBASE_SENDER_ID": "123456789",
 "FIREBASE_APP_ID": "1:123456789:android:abcdef",
 "FIREBASE_API_KEY": "AIza$(printf 'D%.0s' {1..35})", "CONNECTION_EMULATOR_HOST": "$host"}
EOF
build() { # name code [define file]
  flutter build apk --debug --build-number "$2" --dart-define=CONNECTION_EMULATOR_HOST="$host" \
    ${3:+--dart-define-from-file="$3"} || exit 1
  cp build/app/outputs/flutter-apk/app-debug.apk "$work/$1.apk"
}
build transition 4 "$work/compiled.json"
build public 10
build repair 11 "$work/compiled.json"
build public-next 12

install_build() { # name: over the installed app, never uninstalling it
  stop
  if dev install -r "$work/$1.apk" >/dev/null; then pass "installed $1 over the app"; else fail "could not install $1"; fi
}
fresh_personal() { # email: a personal build with an account, a rest duration and a note
  dev uninstall "$pkg" >/dev/null 2>&1
  dev install "$work/personal.apk" >/dev/null || { fail 'could not install the personal build'; return 1; }
  launch
  create_account "$1"
  uid="$(uid_of "$project" "$1")"
  set_rest_duration 45
  wait_text '45 s'
}
draft_has() { # text
  document "$project" "users/$uid/state/draft" | grep -q "$1"
}
expect_unscoped_rest() {
  if prefs rest | grep -qx "duration/$uid=45"; then pass 'the personal build keyed rest state by UID alone'; else fail "unexpected personal rest state: $(prefs rest | tr '\n' ' ')"; fi
}
expect_scoped_rest() { # label
  local rest
  rest="$(prefs rest)"
  if grep -qx "duration/$project/$uid=45" <<<"$rest" && ! grep -q "^[a-z]*/$uid=" <<<"$rest"; then
    pass "$1: rest state moved to $project"
  else
    fail "$1: rest state is '$(tr '\n' ' ' <<<"$rest")'"
  fi
}
expect_recovery_record() { # expected-state label
  local actual
  actual="$(dev exec-out run-as "$pkg" cat no_backup/connection.json 2>/dev/null |
    python3 -I -c 'import json,sys
r=json.load(sys.stdin)
print("{} {} {} {}".format(r["phase"], r.get("config", {}).get("projectId", "-"),
  str(r.get("importedCompiled")).lower(),
  str(r.get("persistenceSafetyEstablished")).lower()))')"
  if [[ "$actual" == "$1" ]]; then pass "$2: durable record is $actual"; else fail "$2: record is '$actual', expected '$1'"; fi
}

# Test-only project selection: advance a disconnected record while retaining
# its durable migration flags and setting the project/journal state.
connect_uncertain_fixture() { # a|b|legacy
  local body encoded project_id
  project_id="$(config "$1" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["projectId"])')"
  stop
  body="$(dev exec-out run-as "$pkg" cat no_backup/connection.json 2>/dev/null |
    python3 -I -c 'import json,sys
r=json.load(sys.stdin)
assert r["phase"] == "disconnected"
assert r["importedCompiled"] is True
assert r["persistenceSafetyEstablished"] is False
r["phase"]="connected"
r["config"]=json.loads(sys.argv[1])
r["journalOpened"]=False
print(json.dumps(r))' "$(config "$1")")" || {
    fail "could not preserve the disconnected migration flags for $1"
    return 1
  }
  encoded="$(printf '%s' "$body" | base64 | tr -d '\n')"
  dev shell "run-as $pkg sh -c 'echo $encoded | base64 -d > no_backup/connection.json'"
  expect_recovery_record "connected $project_id true false" "$1 fixture"
}

expect_gate() { # label: launches the installed public build in a fresh process
  local sum
  stop
  sum="$(storage_sum)"
  launch
  wait_text 'Finish moving from your personal build' && pass "$1: public build shows the migration gate"
  ui
  if [[ -n "$(find_text 'Connect Firebase')" ]]; then fail "$1: the gate offers setup"; fi
  if logs | grep -q 'connect:bound'; then fail "$1: the public build started Firebase"; else pass "$1: Firebase never started"; fi
  stop
  if [[ "$(storage_sum)" == "$sum" ]]; then pass "$1: data left unread and intact"; else fail "$1: the gate changed the data"; fi
}

echo "== personal → offline transition build → public gate → repair build → public"
fresh_personal "bridge-$run@example.com"
expect_unscoped_rest
offline
type_into 'Workout note' 'Bridge draft 5x5'
dev shell input keyevent 4
wait_text 'Bridge draft 5x5'
sleep 3 # the note's debounced write
stop
if draft_has 'Bridge draft 5x5'; then fail 'the draft synced while offline'; else pass 'the draft is pending offline'; fi
install_build transition
launch
tap 'Start the move'
wait_log 'migration:tagged'
wait_text "Moving $project" && pass 'the transition build waits for the offline draft'
expect_phase "migrating $project" 'interrupted move'
install_build public
expect_gate 'interrupted move'
expect_phase "migrating $project" 'after the gate'
install_build repair
launch
wait_text "Moving $project" && pass 'the repair build resumes the move without asking'
online
wait_text 'The move is complete' 120 && pass 'the move completes once online'
expect_phase "connected $project" 'repaired move'
if draft_has 'Bridge draft 5x5'; then pass 'the offline draft synced to its project'; else fail 'the offline draft never synced'; fi
expect_scoped_rest 'repaired move'
tap 'Open journal'
wait_text 'Bridge draft 5x5' && pass 'the journal opens with the draft'
install_build public-next
launch
wait_log "ready $project" && pass 'the public release connects the same project'
wait_text 'Bridge draft 5x5' && pass 'the public release keeps the signed-in journal'
wait_text '45 s' && pass 'the public release keeps the rest duration'
ui
if [[ -n "$(find_text 'Connect Firebase')$(find_text 'Sign in')" ]]; then fail 'the public release asked for setup or sign-in'; else pass 'no setup or sign-in after the upgrade'; fi

echo "== personal → public gate (skipped transition) → repair build"
fresh_personal "skip-$run@example.com"
type_into 'Workout note' 'Skipped bridge note'
dev shell input keyevent 4
for _ in $(seq 30); do draft_has 'Skipped bridge note' && break; sleep 1; done
set_document "$project" "users/$uid/settings/ai" '{"typesafeApiKey":{"stringValue":"jev-test-key-AAAA"}}'
install_build public
expect_gate 'skipped transition'
expect_phase 'none -' 'skipped transition'
install_build repair
launch
tap 'Start the move'
wait_text 'The move is complete' 120 && pass 'the repair build recovers a skipped transition'
expect_scoped_rest 'skipped transition'
tap 'Open journal'
wait_text 'Skipped bridge note' && pass 'the journal is intact'

echo "== explicit disconnect without import, then the same UID in another project"
tap 'Disconnect project' && tap 'Disconnect'
wait_text 'Connect Firebase' 90
ui
if [[ -n "$(find_text 'Start the move')" ]]; then fail 'the repair build offered the move again'; else pass 'no import after a disconnect'; fi
imported="$(dev exec-out run-as "$pkg" cat no_backup/connection.json | python3 -I -c 'import json,sys; r=json.load(sys.stdin); print(r["phase"], r["importedCompiled"])')"
[[ "$imported" == "disconnected True" ]] && pass 'the record remembers the import' || fail "record is '$imported'"
expect_persistence "$project" 'migration disconnect'
stop
launch
wait_text 'Connect Firebase' && pass 'still no import after a restart'
ui
[[ -z "$(find_text 'Start the move')" ]] || fail 'the move was offered after a restart'
if prefs rest | grep -q "$project/"; then fail "the disconnect left $project's rest state"; else pass "the disconnect removed $project's rest state"; fi
# The Auth emulator serves every app from its default project, the personal build's, so the
# same account signs in to B with the same UID. Firestore keeps B's data apart.
stop
seed connected b true
launch
sign_in "skip-$run@example.com"
wait_text '90 s' && pass 'the same UID in B has its own rest duration'
ui
[[ -z "$(find_text 'Skipped bridge note')" ]] && pass "B shows none of $project's journal" || fail "B shows $project's note"
tap 'AI settings' && wait_text $'Jev API key\nNo key saved' && pass "B has none of $project's AI settings"
dev shell input keyevent 4

echo "== a signed-out legacy queue survives migration, disconnect and A → B → A"
legacy_email="queued-$run@example.com"
fresh_personal "$legacy_email"
legacy_uid="$uid"
offline
type_into 'Workout note' 'Legacy queued draft'
dev shell input keyevent 4
wait_text 'Legacy queued draft'
sleep 3 # let the legacy draft enter Firestore's offline mutation queue
if draft_has 'Legacy queued draft'; then
  fail 'the legacy draft synced before sign-out'
else
  pass 'the legacy draft is pending before sign-out'
fi
tap 'Sign out'
wait_text 'Sign in' && pass 'the legacy build signed out account A without a write barrier'

# Keep the device offline through migration and cleanup: a later A sign-in must
# be what sends the old mutation, rather than migration or another project.
install_build transition
launch
tap 'Start the move'
wait_text 'The move is complete' 120 && pass 'migration finishes with A signed out'
expect_recovery_record "connected $project true false" 'signed-out migration'
expect_persistence "$project" 'signed-out migration'
tap 'Open journal'
wait_text 'Sign in'
process_a_journal="$(pid)"
disconnect_from_sign_in
wait_text 'Connect Firebase' 90
expect_recovery_record 'disconnected - true false' 'A disconnect'
expect_persistence "$project" 'A disconnect with a signed-out queue'
if [[ "$(pid)" != "$process_a_journal" ]]; then
  pass 'A disconnect restarted into setup'
else
  fail 'A disconnect reused its process'
fi
process_a="$(pid)"

connect_uncertain_fixture b
launch
wait_log 'ready demo-pawisdom-b'
if [[ "$(pid)" != "$process_a" ]]; then
  pass 'B runs in a fresh process after A'
else
  fail 'B reused A process'
fi
expect_recovery_record 'connected demo-pawisdom-b true false' 'B connection'
online
sign_in "$legacy_email"
if [[ "$(uid_of "$project" "$legacy_email")" == "$legacy_uid" ]]; then
  pass 'B signed in with the original A UID'
else
  fail 'B did not use the original A UID'
fi
ui
if [[ -z "$(find_text 'Legacy queued draft')" ]]; then
  pass "B cannot read A's retained local journal"
else
  fail "B read A's retained local journal"
fi
if document demo-pawisdom-b "users/$legacy_uid/state/draft" | grep -q 'Legacy queued draft'; then
  fail "A's queued draft reached B's backend"
else
  pass "A's queued draft is absent from B's backend"
fi
if draft_has 'Legacy queued draft'; then
  fail "A's queued draft synced before returning to A"
else
  pass "A's queued draft remains pending while B is active"
fi
process_b="$(pid)"
tap 'Disconnect project' && tap 'Disconnect'
wait_text 'Connect Firebase' 90
if [[ "$(pid)" != "$process_b" ]]; then
  pass 'B disconnect restarted into setup'
else
  fail 'B disconnect reused its process'
fi
expect_recovery_record 'disconnected - true false' 'B disconnect'
expect_persistence demo-pawisdom-b 'B disconnect with migrated uncertainty'
expect_persistence "$project" 'A cache after B disconnect'

connect_uncertain_fixture legacy
launch
wait_log "ready $project"
if [[ "$(pid)" != "$process_b" ]]; then
  pass 'A returns in a fresh process after B'
else
  fail 'A reused B process'
fi
expect_recovery_record "connected $project true false" 'A reconnection'
expect_persistence "$project" 'A cache before account recovery'
sign_in "$legacy_email"
wait_text 'Legacy queued draft' && pass 'A recovered its queued draft locally'
for _ in $(seq 30); do draft_has 'Legacy queued draft' && break; sleep 1; done
if draft_has 'Legacy queued draft'; then
  pass "A's queued draft reached the original emulator backend"
else
  fail "A's queued draft did not reach the original emulator backend"
fi
expect_recovery_record "connected $project true false" 'A after queue recovery'

echo "== process death during the move"
fresh_personal "death-$run@example.com"
type_into 'Workout note' 'Death note'
dev shell input keyevent 4
for _ in $(seq 30); do draft_has 'Death note' && break; sleep 1; done
stop
snapshot "$work/personal.tar"
install_build transition
for step in 'replace migrating' "connect:bound $project" 'migration:connected' 'migration:tagged' \
  'migration:synced' 'replace connected' 'migration:saved'; do
  echo "-- $step"
  restore "$work/personal.tar"
  fault "$step"
  launch
  tap 'Start the move'
  wait_log "killed at $step" || continue
  [[ -n "$(pid)" ]] && stop
  launch
  # Nothing was saved before the migrating phase: the build asks again.
  if [[ "$step" == 'replace migrating' ]]; then tap 'Start the move'; fi
  if [[ "$step" == 'migration:saved' ]]; then
    wait_log "ready $project" && pass "$step: the next launch opens the journal"
  else
    wait_text 'The move is complete' 90 && pass "$step: the move resumes and completes"
    tap 'Open journal'
  fi
  wait_text 'Death note' && pass "$step: the journal is intact"
  expect_phase "connected $project" "$step"
  expect_bound_only "$project" "$step resumed"
  expect_scoped_rest "$step"
done

finish
