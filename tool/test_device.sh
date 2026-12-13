#!/usr/bin/env bash
set -euo pipefail

node tool/device_model_fixture.mjs &
fixture=$!
trap 'kill "$fixture" 2>/dev/null || true' EXIT
sleep 1
kill -0 "$fixture"
flutter test integration_test --dart-define=USE_FIREBASE_EMULATORS=true "$@"
