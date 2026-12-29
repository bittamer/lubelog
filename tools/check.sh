#!/usr/bin/env bash
# Every local check. The three quick groups run side by side. The Compose test follows on its own.
set -euo pipefail
cd "$(dirname "$0")"
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT
(cd ../backend && uv sync --locked --quiet)
(cd ../frontend && flutter pub get --enforce-lockfile >/dev/null)

declare -A jobs
./check-backend.sh >"$logs/backend" 2>&1 & jobs[backend]=$!
./api.sh --check >"$logs/contract" 2>&1 & jobs[contract]=$!
./check-frontend.sh --reporter failures-only >"$logs/frontend" 2>&1 & jobs[frontend]=$!
failed=0
for name in backend contract frontend; do
  if wait "${jobs[$name]}"; then echo "== $name passed"; else echo "== $name FAILED"; failed=1; fi
  tail -n 40 "$logs/$name"
done
[ "$failed" -eq 0 ]
./e2e.sh "$@"
