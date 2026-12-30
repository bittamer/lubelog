#!/usr/bin/env bash
# Build the image, start a disposable Compose installation, create its administrator with the
# operator command and drive it with a phone-sized browser. Then back it up by hand and on a
# schedule, delete everything, restore the backup, compare every private file and sign in again.
# Removes the installation afterwards.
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
# Every private file with its checksum, wherever /media is.
files() { operate worker sh -c 'cd /media && find . -type f -exec sha256sum {} + | sort -k 2'; }
# The browser tests may be filtered down to none that upload.
docker compose exec -T worker sh -c 'mkdir -p -m 700 /media/garages && echo synthetic > /media/garages/unlisted.txt'

# Take a backup and copy it off the installation. It leaves out the file that no row names.
docker compose exec -T worker python manage.py backup_installation --output /backups/e2e.tar.gz
docker compose exec -T worker cat /backups/e2e.tar.gz >"$work/e2e.tar.gz"
tar --extract --gzip --to-stdout --file "$work/e2e.tar.gz" manifest.json >"$work/manifest.json"
grep '"scope": "complete"' "$work/manifest.json"
files | grep -v unlisted >"$work/files" || true
for name in ODX_SECRET_KEY ODX_DB_PASSWORD; do
  value=$(sed -n "s/^$name=//p" "$work/env")
  if grep --fixed-strings --quiet -- "$value" "$work/manifest.json"; then
    fail "The archive names the value of $name"
  fi
done

# An administrator turns the schedule on. The worker follows by itself.
docker compose exec -T worker python manage.py shell --command "
from apps.operations.models import InstallationSettings
InstallationSettings.objects.update_or_create(pk=1, defaults={'backup_schedule': 'daily'})" >/dev/null
for attempt in $(seq 60); do
  scheduled=$(docker compose exec -T worker sh -c 'ls /backups/odometrix-scheduled-*.tar.gz 2>/dev/null' || true)
  [ -z "$scheduled" ] || break
  [ "$attempt" -lt 60 ] || fail "The worker made no scheduled backup"
  sleep 1
done
docker compose exec -T worker python manage.py verify_backup --input "$scheduled" | grep 'Scope: complete'

# Rehearse the restore beside the live installation, with a database and files of its own.
docker compose exec -T db createdb --username odometrix rehearsal
operate --env ODX_DB_NAME=rehearsal --env ODX_MEDIA_ROOT=/tmp/media worker \
  python manage.py restore_installation --input /backups/e2e.tar.gz
operate --env ODX_DB_NAME=rehearsal worker python manage.py bootstrap_admin --username owner --if-missing |
  grep 'already exists' || fail "The rehearsal has no administrator"

# Lose the database, the files, the backup volume and every container. Start again from the copy.
docker compose down --volumes --timeout 5
docker compose up --detach --wait db
operate worker sh -c 'cat > /backups/e2e.tar.gz' <"$work/e2e.tar.gz"
operate worker sh -c 'head -c 5000 /backups/e2e.tar.gz > /backups/cut.tar.gz'
if operate worker python manage.py restore_installation --input /backups/cut.tar.gz --yes; then
  fail "A damaged backup was accepted"
fi
operate worker python manage.py restore_installation --input /backups/e2e.tar.gz
docker compose up --detach --wait --wait-timeout 120
files | diff "$work/files" - || fail "The private files differ from before"
echo "$(wc -l <"$work/files") private files came back unchanged."
browse -k 'signs_in_reloads or masked'
echo "Recovered the installation from its backup."
