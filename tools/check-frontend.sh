#!/usr/bin/env bash
# Formatting, translations, analysis, widget and golden tests for Flutter.
set -euo pipefail
cd "$(dirname "$0")/../frontend"
flutter pub get --enforce-lockfile >/dev/null
dart format --output=none --set-exit-if-changed .
../tools/l10n.sh --check
flutter analyze --no-pub
flutter test --no-pub "$@"
