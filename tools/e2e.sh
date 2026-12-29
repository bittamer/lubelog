#!/usr/bin/env bash
# Build the image, start a disposable Compose installation, create its administrator with the
# operator command and drive it with a phone-sized browser. Removes the installation afterwards.
#   tools/e2e.sh [--no-build] [pytest arguments]
# CHROMIUM_PATH selects a browser binary. ODX_SCREENSHOTS names a directory for screenshots.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
export COMPOSE_PROJECT_NAME="odometrix-e2e-$$" COMPOSE_ENV_FILES="$work/env"
# Values from the caller's shell would win over the file.
unset "${!ODX_DB@}" ODX_SECRET_KEY ODX_AUTH_MODE ODX_BIND_ADDRESS
export ODX_PORT=$port ODX_PUBLIC_ORIGIN="http://localhost:$port"

tools/init-env.sh "$work/env"
cleanup() {
  status=$?
  [ "$status" -eq 0 ] || docker compose logs --tail 60 || true
  docker compose down --volumes --timeout 5 >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

if [ "${1:-}" = --no-build ]; then shift; else docker compose build; fi
docker compose up --detach --wait --wait-timeout 120

export ODX_E2E_PASSWORD
ODX_E2E_PASSWORD=$(head -c 18 /dev/urandom | base64)
printf '%s\n' "$ODX_E2E_PASSWORD" | docker compose exec -T web \
  python manage.py bootstrap_admin --username owner --display-name 'Sari Wulandari' --password-stdin
if printf 'another-Passphrase-77\n' | docker compose exec -T web \
  python manage.py bootstrap_admin --username intruder --password-stdin; then
  echo "A second administrator was created" >&2
  exit 1
fi

ODX_E2E_ORIGIN=$ODX_PUBLIC_ORIGIN uv run --project backend --locked --group e2e \
  pytest --config-file tools/e2e/pytest.ini tools/e2e "$@"
