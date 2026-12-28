#!/usr/bin/env bash
# Run every end-to-end file at once, each against its own isolated Pocket ID and database.
set -uo pipefail
cd "$(dirname "$0")"
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT
declare -A jobs
for file in test_*.py; do
  python -B -m pytest -q --tb=short --durations=3 "$file" >"$logs/$file" 2>&1 &
  jobs[$file]=$!
done
status=0
for file in "${!jobs[@]}"; do
  wait "${jobs[$file]}" || status=1
  echo "== $file"
  tail -n "${ODX_LOG_LINES:-30}" "$logs/$file"
done
exit "$status"
