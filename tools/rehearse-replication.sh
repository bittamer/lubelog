#!/usr/bin/env bash
# Copy backups to an S3-compatible destination, cut the connection, kill a copy halfway, delete the
# whole installation and recover a second one from the destination alone. Everything is synthetic
# and deleted on exit, there as well.
#   tools/rehearse-replication.sh [--no-build] [--destination <backup.env> <credentials>]
# Without --destination a disposable Versity S3 Gateway on this computer is the destination. With it, the two
# files are used as deploy/replication.yaml does, but always under a new prefix of its own. The
# credentials then also need permission to delete, to clean up. Nothing prints where it is.
# ODX_IMAGE may name another image.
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
kind=replication
. tools/replication/rig.sh
installation a
trap cleanup EXIT
[ "$build" = no ] || docker compose build
make_destination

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
