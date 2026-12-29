#!/bin/sh
# Start one Odometrix process. Anything that is not a known process name runs as a command.
set -eu
case "${1:-web}" in
  web)
    # The web process owns migrations. Others wait until it is healthy.
    python manage.py migrate --noinput
    exec gunicorn config.wsgi --bind 0.0.0.0:8000 --workers "${ODX_WEB_WORKERS:-2}" --threads 4 \
      --worker-tmp-dir /dev/shm --no-control-socket --access-logfile -
    ;;
  worker) exec python manage.py run_worker ;;
  *) exec "$@" ;;
esac
