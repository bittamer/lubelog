#!/usr/bin/env bash
# Run a command against a disposable PostgreSQL that lives in memory and dies with the script.
set -euo pipefail
image=postgres:17-alpine
id=$(docker run --detach --rm --publish 127.0.0.1::5432 --tmpfs /var/lib/postgresql/data \
  --env POSTGRES_USER=odometrix --env POSTGRES_PASSWORD=tests-only \
  "$image" -c fsync=off -c full_page_writes=off)
trap 'docker rm --force "$id" >/dev/null' EXIT
port=$(docker port "$id" 5432/tcp | head -n1)
export ODX_DB_HOST=127.0.0.1 ODX_DB_PORT="${port##*:}" ODX_DB_PASSWORD=tests-only
for attempt in $(seq 60); do
  # The setup server listens only on a socket, so TCP means the real one is up.
  docker exec "$id" pg_isready --quiet --host 127.0.0.1 && break
  [ "$attempt" -lt 60 ] || { echo "PostgreSQL did not start" >&2; exit 1; }
  sleep 0.5
done
"$@"
