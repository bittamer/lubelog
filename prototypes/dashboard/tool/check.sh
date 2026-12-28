#!/usr/bin/env bash
# Formatting, analysis and tests, side by side. Prints each result in order.
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
dart format --set-exit-if-changed --output=none lib test > "$out/format" 2>&1 & format=$!
flutter analyze > "$out/analyze" 2>&1 & analyze=$!
flutter test -j 6 --reporter failures-only > "$out/test" 2>&1 & test=$!
status=0
wait $format || status=1; cat "$out/format"
wait $analyze || status=1; cat "$out/analyze"
wait $test || status=1; cat "$out/test"
exit $status
