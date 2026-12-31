#!/usr/bin/env bash
# Upgrade disposable installations with tools/upgrade.py and go back. Four run side by side:
#   refusals  Checks that fail leave the running installation untouched.
#   outage    The terminal, and then the destination, goes away during the recovery point. The same
#             containers go on.
#   broken    A migration breaks halfway. The previous image and its backup come back.
#   upgraded  An upgrade works, more is entered, and the previous image and its backup come back.
# Going back uses the destination alone. Everything is synthetic, carries a random name and is
# deleted on exit, there as well.
#   tools/rehearse-upgrade.sh [--from <image>] [--to <image>] [--destination <backup.env> <credentials>]
# Both versions come from this checkout unless they name local images. The next version gets
# migrations of its own in any case. Images are never pulled or pushed. --destination works as in
# tools/rehearse-replication.sh, but then no outage is rehearsed. ODX_PARTS says how many run at once
# (4). Each needs three Docker networks, and Docker has room for about thirty.
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1
cd "$(dirname "$0")/.."
umask 077
parts_at_once=${ODX_PARTS:-4}
if [[ ! "$parts_at_once" =~ ^[1-4]$ ]]; then
  echo 'ODX_PARTS must be between 1 and 4.' >&2
  exit 2
fi
part='' from='' to='' destination=''
while [ $# -gt 0 ]; do
  case "$1" in
    --from) from=$2; shift 2 ;;
    --to) to=$2; shift 2 ;;
    --destination) destination=$(realpath "$2"); credentials=$(realpath "$3"); shift 3 ;;
    --part) part=$2 images=$3; shift 3 ;; # Only this script itself passes it.
    *) sed -n '10s/^# *//p' "$0" >&2; exit 2 ;;
  esac
done
unset ODX_IMAGE # The tool refuses one that would win over the env file.

derive() { # <tag> <SQL of the second migration>
  docker build --quiet --tag "$1" --build-arg "BASE=$images-older" --build-arg "SECOND=$2" - >/dev/null <<'DOCKERFILE'
ARG BASE
FROM $BASE
ARG SECOND
COPY --chmod=644 <<PYTHON /app/apps/operations/migrations/0901_rehearsal.py
from pathlib import Path
from django.db import migrations
latest = max(path.stem for path in Path(__file__).parent.glob("0[0-8]*.py"))
class Migration(migrations.Migration):
    dependencies = [("operations", latest), ("vehicles", "0001_initial")]
    operations = [migrations.RunSQL("ALTER TABLE vehicles_vehicle ADD COLUMN rehearsed integer NOT NULL DEFAULT 7")]
PYTHON
COPY --chmod=644 <<PYTHON /app/apps/operations/migrations/0902_rehearsal.py
from django.db import migrations
class Migration(migrations.Migration):
    dependencies = [("operations", "0901_rehearsal")]
    operations = [migrations.RunSQL("$SECOND")]
PYTHON
DOCKERFILE
}

if [ -z "$part" ]; then
  # Docker build may otherwise pull a missing FROM image from a registry.
  for supplied in "$from" "$to"; do
    [ -z "$supplied" ] || docker image inspect -- "$supplied" >/dev/null
  done
  id=$(od -An -N12 -tx1 /dev/urandom | tr -d ' ')
  images="odometrix:rehearsal-$id"
  logs=$(mktemp -d)
  kept=
  forget_all() {
    docker images --filter "reference=$images*" --format '{{.Repository}}:{{.Tag}}' |
      xargs --no-run-if-empty docker image rm >/dev/null || true
    [ -z "$kept" ] || docker image rm "$kept" >/dev/null 2>&1 || true
    rm -rf "$logs"
  }
  trap forget_all EXIT
  if [ -z "$from" ] || [ -z "$to" ]; then docker build --quiet --tag "$images" . >/dev/null; fi
  # A label makes the previous version unlike any other image here.
  docker build --quiet --tag "$images-previous" --build-arg "BASE=${from:-$images}" - >/dev/null <<DOCKERFILE
ARG BASE
FROM \$BASE
LABEL odometrix.rehearsal=$id
DOCKERFILE
  kept=odometrix:kept-$(docker image inspect --format '{{.Id}}' "$images-previous" | cut -c 8-19)
  docker tag "${to:-$images}" "$images-older"
  derive "$images-next" "CREATE TABLE operations_rehearsal AS SELECT id FROM vehicles_vehicle"
  derive "$images-broken" "SELECT 1/0"
  options=() parts=(refusals broken upgraded)
  if [ -n "$destination" ]; then options=(--destination "$destination" "$credentials"); else parts+=(outage); fi
  declare -A running
  failed=0
  for ((at = 0; at < ${#parts[@]}; at += parts_at_once)); do
    batch=("${parts[@]:at:parts_at_once}")
    for part in "${batch[@]}"; do
      tools/rehearse-upgrade.sh "${options[@]}" --part "$part" "$images" >"$logs/$part" 2>&1 & running[$part]=$!
    done
    for part in "${batch[@]}"; do
      if wait "${running[$part]}"; then said=passed; else said=FAILED failed=1; fi
      cat "$logs/$part"
      echo "== $part $said after $SECONDS seconds"
    done
  done
  exit "$failed"
fi

kind=upgrade
. tools/replication/rig.sh
tag="$images-$part" # Each part may move or remove its own names.
for one in previous next broken older; do docker tag "$images-$one" "$tag-$one"; done
installation a
sed -i "s|^ODX_IMAGE=.*|ODX_IMAGE=$tag-previous|" "$COMPOSE_ENV_FILES"
trap cleanup EXIT

upgrade() { tools/upgrade.py "$@" 2>&1 | tee -a "$work/said" | sed 's/^/   /'; }
refused() { # <what it says> <arguments>
  local says=$1
  shift
  if upgrade "$@" >"$work/refusal"; then fail "It was not refused: $says"; fi
  grep -F -- "$says" "$work/refusal" || { cat "$work/refusal" >&2; fail "It did not say: $says"; }
}
schedule_backups() {
  ask "from apps.operations.models import InstallationSettings as Chosen; Chosen.objects.update_or_create(pk=1, defaults={'backup_schedule': 'daily'})" >/dev/null
  await ok 200
}
containers() { docker compose ps --all --quiet web worker db; }
# shellcheck disable=SC2046
same_containers() { docker inspect --format '{{.Id}} {{.Image}} {{.RestartCount}}' $(containers); }
schema() { docker compose exec -T db psql --username odometrix -Atc 'SELECT app, name FROM django_migrations ORDER BY 1, 2'; }
# shellcheck disable=SC2046
untouched() { # Containers and when they started, schema, private files, archives and the env file.
  same_containers
  docker inspect --format '{{.State.StartedAt}} {{.State.Health.Status}}' $(containers)
  schema
  files
  docker compose exec -T worker ls -l /backups
  sha256sum "$COMPOSE_ENV_FILES"
}
runs() { # <image>. In both services, and in whatever a later docker compose command would start.
  local identity one
  identity=$(docker image inspect --format '{{.Id}}' "$1")
  for one in web worker; do
    [ "$(docker inspect --format '{{.Image}}' "$(docker compose ps --quiet "$one")")" = "$identity" ] ||
      fail "$one does not run $1"
  done
  one=$(docker compose config --format json |
    python3 -c 'import json, sys; print(json.load(sys.stdin)["services"]["web"]["image"])')
  [ "$(docker image inspect --format '{{.Id}}' "$one")" = "$identity" ] || fail "The env file chooses $one"
}
back() { # Only the destination has the archives.
  docker compose run --rm --no-deps -T worker sh -c 'rm /backups/*' 2>>"$work/said"
  refused 'Pass --yes to go ahead' recover
  upgrade recover --yes
  runs "$images-previous"
  schema | diff "$work/schema" - || fail "The schema is not the previous one"
  household compare
}

refusals() {
  refused 'FAIL  Every backup was copied off this server and read back' run "$tag-next"
  schedule_backups
  untouched >"$work/before"
  docker image save --output "$work/image.tar" "$tag-next"
  docker image rm "$tag-next" >/dev/null
  refused 'FAIL  The image is on this computer' run "$tag-next"
  docker image load --quiet --input "$work/image.tar" >/dev/null
  rm "$work/image.tar"
  refused 'FAIL  The image has a version and no registry' run odometrix:latest
  refused 'FAIL  The database has room for the migrations' run "$tag-next" --keep-free 1000000
  sed 's|^AWS_ENDPOINT_URL_S3=.*|AWS_ENDPOINT_URL_S3=https://127.0.0.1:1|' "$ODX_BACKUP_ENV" >"$work/nowhere.env"
  ODX_BACKUP_ENV="$work/nowhere.env" refused 'FAIL  The destination answers and has backups' run "$tag-next"
  untouched | diff "$work/before" - || fail "A refused upgrade changed something"
  household compare
  docker compose stop --timeout 90 worker 2>>"$work/said"
  refused 'FAIL  worker is healthy' run "$tag-next"
  [ -z "$(docker compose ps --quiet worker)" ] || fail "The check started the worker"
  docker compose up --detach --wait 2>>"$work/said"
  echo "== Every refused upgrade left containers, schema, files and settings as they were."
}

outage() {
  schedule_backups
  { same_containers; schema; sha256sum "$COMPOSE_ENV_FILES"; } >"$work/before"
  tools/upgrade.py run "$tag-next" >"$work/interrupted" 2>&1 & local tool=$!
  until [ -z "$(docker compose ps --quiet web)" ]; do sleep 0.2; done
  kill -HUP "$tool" # The terminal went away.
  if wait "$tool"; then fail "The upgrade went on without its terminal"; fi
  grep -F 'Interrupted by SIGHUP' "$work/interrupted" || { cat "$work/interrupted"; fail "It was not interrupted"; }
  { same_containers; schema; sha256sum "$COMPOSE_ENV_FILES"; } | diff "$work/before" - || fail "The interruption changed something"
  household compare
  echo "== The terminal went away while web and worker stopped. The same containers went on."

  (
    until [ -z "$(docker compose ps --quiet web)" ]; do sleep 0.2; done
    docker stop --time 1 "$name-s3"
  ) >/dev/null &
  refused 'The previous version runs again. Its data is unchanged.' run "$tag-next"
  wait
  { same_containers; schema; sha256sum "$COMPOSE_ENV_FILES"; } | diff "$work/before" - || fail "The outage changed something"
  household compare
  docker start "$name-s3" >/dev/null # Cleanup empties the prefix.
  for _ in $(seq 20); do ! operate python /tools/destination.py parts >/dev/null || break; sleep 1; done
  echo "== The destination went away during the recovery point. The same containers went on."
}

broken() {
  schedule_backups
  docker tag "$tag-next" "$tag-previous" # As a rebuild under the same name does.
  schema >"$work/schema"
  files >"$work/files"
  refused 'The upgrade did not finish' run "$tag-broken"
  schema | grep 0901_rehearsal >/dev/null || fail "Nothing was migrated before it broke"
  refused 'The last upgrade did not finish' run "$tag-next"
  back
  files | diff "$work/files" - || fail "The private files differ"
  await ok 200
  echo "== A migration broke halfway. The previous image and its backup from the destination are back."
}

upgraded() {
  schedule_backups
  schema >"$work/schema"
  upgrade run "$tag-next"
  # Simulate losing the terminal after the new services start, before recording success.
  sed -i 's/"state": "done"/"state": "migrating"/' "$COMPOSE_ENV_FILES.upgrade"
  upgrade finish
  grep -q '"state": "done"' "$COMPOSE_ENV_FILES.upgrade"
  runs "$tag-next"
  [ "$(docker compose exec -T db psql --username odometrix -Atc 'SELECT rehearsed FROM vehicles_vehicle')" = 7 ] ||
    fail "The vehicle was not migrated"
  household compare
  same_containers >"$work/before"
  docker compose up --detach --wait 2>>"$work/said"
  same_containers | diff "$work/before" - || fail "Compose would start something else"
  await ok 200
  refused 'Going back needs the matching backup' check "$tag-older"
  echo "== Upgraded. The owner signs in and finds the same record and files. An older image is refused."

  untouched >"$work/before"
  sed 's|^AWS_ENDPOINT_URL_S3=.*|AWS_ENDPOINT_URL_S3=https://127.0.0.1:1|' "$ODX_BACKUP_ENV" >"$work/nowhere.env"
  ODX_BACKUP_ENV="$work/nowhere.env" refused 'EndpointConnectionError' recover --yes
  untouched | diff "$work/before" - || fail "A failed fetch disturbed the installation"
  cp "$work/noted" "$work/noted-before"
  household add
  cp "$work/noted-before" "$work/noted"
  back
  { cat "$work/said"; docker compose logs --no-color; } >"$work/logs" 2>&1
  operate python /tools/destination.py leaks <"$work/logs" || fail "A log names the destination"
  echo "== Went back again, without what was entered since. No log names the destination."
}

make_destination
docker compose up --detach --wait --wait-timeout 180 2>>"$work/said"
printf '%s\n' "$ODX_E2E_PASSWORD" | docker compose exec -T web \
  python manage.py bootstrap_admin --username owner --display-name 'Sari Wulandari' --password-stdin >/dev/null
household seed
echo "== $part: the previous version runs, with a record and files."
"$part"
