#!/usr/bin/env bash
# Formatting, analysis, widget and golden tests for Flutter.
set -euo pipefail
cd "$(dirname "$0")/../frontend"
flutter pub get --enforce-lockfile >/dev/null
dart format --output=none --set-exit-if-changed .
flutter analyze --no-pub
flutter test --no-pub "$@"
