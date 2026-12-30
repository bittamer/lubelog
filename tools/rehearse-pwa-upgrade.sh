#!/usr/bin/env bash
# Upgrade a disposable installation while installed apps of the previous release hold unsent records
# and photos. Each app is a Chromium profile of its own that really installs the PWA, is closed and
# opens again after the upgrade. Everything is synthetic and deleted on exit.
#   tools/rehearse-pwa-upgrade.sh [--from <image>] [--to <image>] [pytest arguments]
# Without --from it builds the last release whose device schema is 10, so that storage on the device
# has to migrate too. Without --to it builds this checkout. The server that runs after the upgrade is
# --to with one stricter rule, which the older app cannot know. Images are never pulled or pushed.
# CHROMIUM_PATH selects a full Chromium, because the headless shell cannot install apps.
# ODX_BROWSERS says how many may be open at once (3). ODX_SCREENSHOTS names a directory.
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1
cd "$(dirname "$0")/.."
umask 077
OLDER=b1e63fb9 # Show urgent work on Home, right before schema 11.
from='' to=''
while [ $# -gt 0 ]; do
  case "$1" in
    --from) from=$2; shift 2 ;;
    --to) to=$2; shift 2 ;;
    *) break ;;
  esac
done
unset "${!ODX_DB@}" "${!ODX_OIDC@}" ODX_SECRET_KEY ODX_AUTH_MODE ODX_BIND_ADDRESS ODX_IMAGE COMPOSE_FILE

work=$(mktemp -d)
id=$(od -An -N6 -tx1 /dev/urandom | tr -d ' ')
mine="odometrix:pwa-rehearsal-$id"
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
export COMPOSE_PROJECT_NAME="odometrix-pwa-$id" COMPOSE_ENV_FILES="$work/env"
export ODX_PORT=$port ODX_PUBLIC_ORIGIN="http://localhost:$port"
stories=
cleanup() {
  status=$?
  trap - EXIT
  [ -z "$stories" ] || kill "$stories" 2>/dev/null || true
  [ -z "$stories" ] || wait "$stories" 2>/dev/null || true
  [ "$status" -eq 0 ] || docker compose logs --tail 40 || true
  docker compose down --volumes --timeout 5 >/dev/null 2>&1 || true
  docker images --filter "reference=$mine*" --format '{{.Repository}}:{{.Tag}}' |
    xargs --no-run-if-empty docker image rm >/dev/null || true
  rm -rf "$work"
  exit "$status"
}
trap cleanup EXIT
fail() { echo "$*" >&2; exit 1; }

for supplied in "$from" "$to"; do # Docker build may otherwise pull a missing FROM image.
  [ -z "$supplied" ] || docker image inspect -- "$supplied" >/dev/null
done
if [ -z "$from" ]; then
  from="$mine-from"
  git archive "$OLDER" | docker build --quiet --tag "$from" - >/dev/null
fi
if [ -z "$to" ]; then to="$mine-to"; docker build --quiet --tag "$to" . >/dev/null; fi
# A rule of the next contract. Every payment needs a label.
docker build --quiet --tag "$mine-next" --build-arg "BASE=$to" - >/dev/null <<'DOCKERFILE'
ARG BASE
FROM $BASE
USER root
RUN printf '\n\nExpenseSerializer._declared_fields["label"] = serializers.CharField(max_length=80)\n' \
  >>/app/apps/records/expenses.py
USER odometrix
DOCKERFILE

tools/init-env.sh "$work/env" >/dev/null
sed -i '/^ODX_IMAGE=/d' "$work/env"
echo "ODX_IMAGE=$from" >>"$work/env"
migrations() { docker compose exec -T db psql --username odometrix -Atc 'SELECT count(*) FROM django_migrations'; }
docker compose up --detach --wait --wait-timeout 180 2>"$work/said" || { cat "$work/said" >&2; exit 1; }
before=$(migrations)
ODX_E2E_PASSWORD=$(head -c 18 /dev/urandom | base64)
export ODX_E2E_PASSWORD ODX_E2E_ORIGIN=$ODX_PUBLIC_ORIGIN ODX_REHEARSAL="$work/rehearsal"
printf '%s\n' "$ODX_E2E_PASSWORD" | docker compose exec -T web \
  python manage.py bootstrap_admin --username owner --display-name 'Sari Wulandari' --password-stdin >/dev/null

# The stories run side by side, and each stops where the upgrade happens.
mkdir -p "$ODX_REHEARSAL"
count=$(grep -c '^def test_' tools/pwa_upgrade/test_pwa_upgrade.py)
uv run --project backend --locked --group e2e pytest --config-file tools/pwa_upgrade/pytest.ini \
  tools/pwa_upgrade -n "$count" --basetemp "$work/homes" "$@" & stories=$!
until [ -s "$ODX_REHEARSAL/expected" ] &&
  [ "$(find "$ODX_REHEARSAL" -name 'ready-*' | wc -l)" -ge "$(cat "$ODX_REHEARSAL/expected")" ]; do
  kill -0 "$stories" 2>/dev/null || { wait "$stories" || true; stories=; fail "The stories ended before the upgrade"; }
  sleep 0.2
done
echo "== $(cat "$ODX_REHEARSAL/expected") installed apps hold unsent work. Upgrading after $SECONDS seconds."
docker compose stop --timeout 20 web worker 2>>"$work/said"
sed -i "s|^ODX_IMAGE=.*|ODX_IMAGE=$mine-next|" "$work/env"
docker compose up --detach --wait --wait-timeout 180 2>>"$work/said" || { cat "$work/said" >&2; exit 1; }
after=$(migrations)
[ "$after" -gt "$before" ] || [ "$from" = "$to" ] || fail "The database had nothing to migrate"
echo "== Upgraded after $SECONDS seconds. The database went from $before to $after migrations."
touch "$ODX_REHEARSAL/upgraded"
if wait "$stories"; then stories=; else stories=; exit 1; fi
echo "== Every record and photo arrived once, after $SECONDS seconds."
