#!/usr/bin/env bash
# Sign in through a real Pocket ID v3 with a phone-sized browser. Every part listens on loopback
# only. Each credential is random and everything is deleted on exit.
#   tools/pocket-id.sh [--no-build] [pytest arguments]
# --no-build reuses frontend/build/web. CHROMIUM_PATH selects a browser binary.
# ODX_SCREENSHOTS names a directory for screenshots.
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1
cd "$(dirname "$0")/.."
if [ "${1:-}" = --no-build ]; then shift; else tools/build-web.sh; fi
unset "${!ODX_OIDC@}" ODX_AUTH_MODE ODX_WEB_ROOT
tools/with-postgres.sh uv run --project backend --locked --group e2e \
  pytest --config-file tools/pocket_id/pytest.ini tools/pocket_id "$@"
