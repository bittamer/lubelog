# Shared by the rehearsals that need a destination for backups. Source it from the repository's root
# with kind= set, and destination= and credentials= or an empty destination= for a disposable
# service. Everything it makes carries a random name, and cleanup deletes only that.
# shellcheck shell=bash disable=SC2154
work=$(mktemp -d)
id=$(od -An -N12 -tx1 /dev/urandom | tr -d ' ')
name="odometrix-$kind-$id"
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
make_destination() { # The real one has its bucket already.
  [ -z "$destination" ] || return 0
  local attempt
  for attempt in $(seq 20); do
    ! operate python /tools/destination.py make || return 0
    sleep 1
  done
  fail "The disposable service did not start"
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
