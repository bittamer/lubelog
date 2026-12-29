#!/usr/bin/env bash
# Build the image, start a disposable Compose installation, create its administrator with the
# operator command and drive it with a phone-sized browser. Then back it up, delete everything,
# restore the backup and sign in again. Removes the installation afterwards.
#   tools/e2e.sh [--no-build] [pytest arguments]
# CHROMIUM_PATH selects a browser binary. ODX_SCREENSHOTS names a directory for screenshots.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
export COMPOSE_PROJECT_NAME="odometrix-e2e-$$" COMPOSE_ENV_FILES="$work/env"
# Values from the caller's shell would win over the file.
unset "${!ODX_DB@}" "${!ODX_OIDC@}" ODX_SECRET_KEY ODX_AUTH_MODE ODX_BIND_ADDRESS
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

# An override in COMPOSE_FILE may name another image, so that two checkouts can test side by side.
image=$(docker compose config --format json | python3 -c 'import json, sys; print(json.load(sys.stdin)["services"]["web"]["image"])')

fail() { echo "$*" >&2; exit 1; }
inspect() { docker inspect --format "$2" "$(docker compose ps --quiet "$1")"; }
# A caller may use another tag through COMPOSE_FILE, for instance to leave odometrix:local alone.
image=$(docker compose config --format json |
  python3 -c 'import json, sys; print(json.load(sys.stdin)["services"]["web"]["image"])')
for service in web worker; do
  [ "$(inspect "$service" '{{.State.Health.Status}}')" = healthy ] || fail "$service is not healthy"
  [ "$(inspect "$service" '{{.Config.Image}}')" = "$image" ] || fail "$service runs another image"
done
[ "$(inspect web '{{.Image}}')" = "$(inspect worker '{{.Image}}')" ] || fail "The images differ"
private="${COMPOSE_PROJECT_NAME}_private"
[ "$(docker network inspect --format '{{.Internal}}' "$private")" = true ] || fail "$private has a way out"
for service in worker db; do
  networks=$(inspect "$service" '{{range $name, $_ := .NetworkSettings.Networks}}{{$name}} {{end}}')
  [ "$networks" = "$private " ] || fail "$service joins $networks"
  [ "$(inspect "$service" '{{len .HostConfig.PortBindings}}')" = 0 ] || fail "$service publishes a port"
done
docker compose logs worker | grep 'job.finished .*name=clear_sessions status=succeeded' >/dev/null ||
  fail "The worker did not run its job"
echo "Web and worker are healthy from one image. The worker and PostgreSQL are private."

export ODX_E2E_PASSWORD
ODX_E2E_PASSWORD=$(head -c 18 /dev/urandom | base64)
printf '%s\n' "$ODX_E2E_PASSWORD" | docker compose exec -T web \
  python manage.py bootstrap_admin --username owner --display-name 'Sari Wulandari' --password-stdin
if printf 'another-Passphrase-77\n' | docker compose exec -T web \
  python manage.py bootstrap_admin --username intruder --password-stdin; then
  fail "A second administrator was created"
fi

browse() {
  ODX_E2E_ORIGIN=$ODX_PUBLIC_ORIGIN uv run --project backend --locked --group e2e \
    pytest --config-file tools/e2e/pytest.ini tools/e2e "$@"
}
browse "$@"

operate() { docker compose run --rm --no-deps -T "$@"; }
# Take a backup and copy it off the installation.
docker compose exec -T worker python manage.py backup_database --output /backups/e2e.tar.gz
docker compose exec -T worker cat /backups/e2e.tar.gz >"$work/e2e.tar.gz"
tar --extract --gzip --to-stdout --file "$work/e2e.tar.gz" manifest.json | grep '"scope": "database-only"'

# Rehearse the restore in a separate database, beside the live one.
docker compose exec -T db createdb --username odometrix rehearsal
operate --env ODX_DB_NAME=rehearsal worker python manage.py restore_database --input /backups/e2e.tar.gz
operate --env ODX_DB_NAME=rehearsal worker python manage.py bootstrap_admin --username owner --if-missing |
  grep 'already exists' || fail "The rehearsal has no administrator"

# Lose the database, the backup volume and every container. Start again from the copy.
docker compose down --volumes --timeout 5
docker compose up --detach --wait db
operate worker sh -c 'cat > /backups/e2e.tar.gz' <"$work/e2e.tar.gz"
operate worker sh -c 'head -c 5000 /backups/e2e.tar.gz > /backups/cut.tar.gz'
if operate worker python manage.py restore_database --input /backups/cut.tar.gz --yes; then
  fail "A damaged backup was accepted"
fi
operate worker python manage.py restore_database --input /backups/e2e.tar.gz
docker compose up --detach --wait --wait-timeout 120
browse -k 'signs_in_reloads or masked'
echo "Recovered the installation from its backup."
