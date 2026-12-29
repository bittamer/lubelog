"""Container health check. PostgreSQL must answer and hold a fresh heartbeat from this worker."""

import os
import sys

import django
from django.db import Error

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "config.settings")
django.setup()

from apps.operations import worker  # noqa: E402

try:
    status = worker.status_at(worker.last_seen(worker.name()))
except Error as error:
    sys.exit(f"unhealthy: database {type(error).__name__}")
if status is not worker.WorkerStatus.OK:
    sys.exit(f"unhealthy: heartbeat {status}")
