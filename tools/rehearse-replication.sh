#!/usr/bin/env bash
# Copy backups to an S3-compatible destination, cut the connection, kill a copy halfway, delete the
# whole installation and recover a second one from the destination alone. Everything is synthetic
# and deleted on exit, there as well.
#   tools/rehearse-replication.sh [--no-build] [--destination <backup.env> <credentials>]
# Without --destination a disposable Versity S3 Gateway on this computer is the destination. With it, the two
# files are used as deploy/replication.yaml does, but always under a new prefix of its own. The
# credentials then also need permission to delete, to clean up. Nothing prints where it is.
# COMPOSE_FILE may name another image.
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1
cd "$(dirname "$0")/.."
umask 077
build=yes destination=
while [ $# -gt 0 ]; do
  case "$1" in
    --no-build) build=no; shift ;;
    --destination) destination=$(realpath "$2"); credentials=$(realpath "$3"); shift 3 ;;
    *) echo "usage: tools/rehearse-replication.sh [--no-build] [--destination <backup.env> <credentials>]" >&2; exit 2 ;;
  esac
done
work=$(mktemp -d)
id=$(od -An -N12 -tx1 /dev/urandom | tr -d ' ')
name="odometrix-replication-$id"
mkdir -m 755 "$work/scripts"
install -m 644 tools/replication/{destination,send}.py "$work/scripts/"
unset "${!ODX_DB@}" "${!ODX_OIDC@}" ODX_SECRET_KEY ODX_AUTH_MODE ODX_BIND_ADDRESS
export COMPOSE_FILE="${COMPOSE_FILE:-compose.yaml}:deploy/replication.yaml"
export ODX_BACKUP_ENV="$work/backup.env" ODX_S3_SECRETS="$work/credentials"
export ODX_E2E_PASSWORD; ODX_E2E_PASSWORD=$(head -c 18 /dev/urandom | base64)

installation() { # Each has its own project, volumes, port and secrets.
  export COMPOSE_PROJECT_NAME="$name-$1" COMPOSE_ENV_FILES="$work/env-$1"
  ODX_PORT=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
  export ODX_PORT ODX_PUBLIC_ORIGIN="http://localhost:$ODX_PORT"
  tools/init-env.sh "$COMPOSE_ENV_FILES" >/dev/null
}
fail() { echo "$*" >&2; exit 1; }
operate() { docker compose run --rm --no-deps -T --volume "$work/scripts:/tools:ro" worker "$@" 2>>"$work/said"; }
household() { uv run --project backend --locked --no-sync python tools/replication/household.py "$ODX_PUBLIC_ORIGIN" "$work/noted" "$1"; }
files() { operate sh -c 'cd /media && find . -type f -exec sha256sum {} + | sort -k 2'; }
ask() { docker compose exec -T web python manage.py shell --verbosity 0 --command "$1" | tail -n 1; }
status() { ask 'from apps.operations import replication; print(replication.status()["status"])'; }
await() { # <status> <seconds>
  local now until=$((SECONDS + $2))
  while now=$(status); [ "$now" != "$1" ]; do
    [ "$SECONDS" -lt "$until" ] || fail "Copies are $now and not $1"
    sleep 1
  done
}
cleanup() {
  result=$?
  if [ "$result" -ne 0 ]; then tail -n 30 "$work/said" || true; docker compose logs --tail 40 worker || true; fi
  [ ! -s "$work/env-b" ] || export COMPOSE_PROJECT_NAME="$name-b" COMPOSE_ENV_FILES="$work/env-b"
  operate python /tools/destination.py clear || { echo "Could not clear the prefix odometrix-rehearsal-$id." >&2; result=1; }
  for one in a b; do
    [ ! -s "$work/env-$one" ] || COMPOSE_PROJECT_NAME="$name-$one" COMPOSE_ENV_FILES="$work/env-$one" \
      docker compose down --volumes --timeout 5 >/dev/null 2>&1 || true
  done
  docker rm --force --volumes "$name-s3" >/dev/null 2>&1 || true
  docker network rm "$name-remote" >/dev/null 2>&1 || true
  rm -rf "$work"
  exit "$result"
}

if [ -n "$destination" ]; then
  sed -E '/^(export )?ODOMETRIX_BACKUP_PREFIX=/d' "$destination" >"$ODX_BACKUP_ENV"
  printf '\nODOMETRIX_BACKUP_PREFIX=odometrix-rehearsal-%s\n' "$id" >>"$ODX_BACKUP_ENV"
  # The credentials file must never override the isolated rehearsal prefix.
  grep -E '^(export )?AWS_(ACCESS_KEY_ID|SECRET_ACCESS_KEY|SESSION_TOKEN)=' "$credentials" >"$ODX_S3_SECRETS"
else
  secret=$(head -c 24 /dev/urandom | base64 | tr '+/' '-_')
  printf '%s\n' AWS_ENDPOINT_URL_S3=https://s3.odometrix.test:9000 AWS_DEFAULT_REGION=synthetic-1 \
    ODOMETRIX_BACKUP_BUCKET=synthetic-backups "ODOMETRIX_BACKUP_PREFIX=odometrix-rehearsal-$id" >"$ODX_BACKUP_ENV"
  printf '%s\n' "AWS_ACCESS_KEY_ID=synthetic-$id" "AWS_SECRET_ACCESS_KEY=$secret" >"$ODX_S3_SECRETS"
  export ODX_RIG="$work/rig" ODX_RIG_NETWORK="$name-remote" COMPOSE_FILE="$COMPOSE_FILE:tools/replication/rig.yaml"
  mkdir "$ODX_RIG"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 2 -subj "/CN=Odometrix rehearsal" \
    -addext "keyUsage=critical,keyCertSign" -keyout "$work/ca.key" -out "$ODX_RIG/ca.crt" 2>/dev/null
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 2 -CA "$ODX_RIG/ca.crt" \
    -CAkey "$work/ca.key" -subj "/CN=s3.odometrix.test" -addext "basicConstraints=critical,CA:FALSE" \
    -addext "authorityKeyIdentifier=keyid" -addext "subjectAltName=DNS:s3.odometrix.test" \
    -keyout "$ODX_RIG/private.key" -out "$ODX_RIG/public.crt" 2>/dev/null
  chmod 644 "$ODX_RIG/ca.crt" # The worker is another user. Only the directory above is private.
  docker network create "$name-remote" >/dev/null
  docker run --detach --name "$name-s3" --network "$name-remote" --network-alias s3.odometrix.test \
    --env ROOT_ACCESS_KEY="synthetic-$id" --env ROOT_SECRET_KEY="$secret" --volume /data \
    --volume "$ODX_RIG:/certs:ro" versity/versitygw:v1.12.0 --region synthetic-1 --port :9000 \
    --cert /certs/public.crt --key /certs/private.key posix /data >/dev/null
fi
installation a
trap cleanup EXIT
[ "$build" = no ] || docker compose build
if [ -z "$destination" ]; then
  for attempt in $(seq 20); do
    ! operate python /tools/destination.py make || break
    [ "$attempt" -lt 20 ] || fail "The disposable service did not start"
    sleep 1
  done
fi

docker compose up --detach --wait --wait-timeout 120 2>>"$work/said"
if docker compose exec -T web env | grep -E '^(AWS_|ODOMETRIX_)' >/dev/null; then fail "Web knows the destination"; fi
printf '%s\n' "$ODX_E2E_PASSWORD" | docker compose exec -T web \
  python manage.py bootstrap_admin --username owner --display-name 'Sari Wulandari' --password-stdin >/dev/null
household seed
ask "
from apps.operations.models import InstallationSettings
InstallationSettings.objects.update_or_create(pk=1, defaults={'backup_schedule': 'daily'})" >/dev/null
await ok 120
echo "== The worker copied its first scheduled backup and read it back."

docker compose stop --timeout 30 worker 2>>"$work/said"
operate python manage.py backup_installation --output /backups/by-hand.tar.gz >/dev/null
if operate python /tools/send.py /backups/by-hand.tar.gz 2; then fail "The copy was not killed"; fi
[ "$(operate python /tools/destination.py parts)" = 2 ] || fail "The parts did not survive"
read -r sent parts < <(operate python /tools/send.py /backups/by-hand.tar.gz)
[ "$parts" -gt 3 ] && [ "$sent" -eq $((parts - 2)) ] || fail "It sent $sent of $parts parts again"
echo "== A copy killed after 2 of $parts parts went on with the other $sent."

docker compose up --detach --wait --wait-timeout 120 2>>"$work/said"
outbound=${ODX_RIG_NETWORK:-${COMPOSE_PROJECT_NAME}_outbound}
docker network disconnect "$outbound" "$(docker compose ps --quiet worker)"
household add
ask 'from apps.operations import jobs; jobs.enqueue("back_up")' >/dev/null
await failing 60
household compare
curl --fail --silent "$ODX_PUBLIC_ORIGIN/api/v1/ready/" >/dev/null || fail "The outage reached the installation"
docker compose exec -T worker sh -c 'ls /backups/odometrix-scheduled-*' | wc -l | grep -qx 2 || fail "No backup was made during the outage"
echo "== During an outage records, files and backups went on. The administration shows that copies fail."
docker network connect "$outbound" "$(docker compose ps --quiet worker)"
await ok 200
echo "== After the outage the worker caught up by itself."

files >"$work/files"
{ cat "$work/said"; docker compose logs --no-color; } >"$work/logs" 2>&1
operate python /tools/destination.py leaks <"$work/logs" || fail "A log names the destination"
docker compose down --volumes --timeout 5 2>>"$work/said"
[ -z "$(docker volume ls --quiet --filter "name=$name-a")" ] || fail "The first installation still has volumes"
echo "== No log names the destination. The first installation and its backups are gone."

installation b
docker compose up --detach --wait db 2>>"$work/said"
operate python manage.py fetch_backup --list | sed 's/^/   /'
operate python manage.py fetch_backup --latest --output /backups/fetched.tar.gz
operate python manage.py restore_installation --input /backups/fetched.tar.gz
docker compose up --detach --wait --wait-timeout 120 web 2>>"$work/said"
files | diff "$work/files" - >/dev/null || fail "The private files differ"
household compare
echo "== A second installation came back from the destination alone, with $(wc -l <"$work/files") identical private files."
