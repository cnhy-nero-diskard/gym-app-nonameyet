#!/usr/bin/env bash
# Runs the device suite against the Auth and Firestore emulators. Model
# decisions come from fakes injected by the tests, so no key or model is needed.
set -euo pipefail

flutter test integration_test --dart-define=USE_FIREBASE_EMULATORS=true "$@"
