"""The worker process: a loop over the job queue, and the heartbeat that shows it is alive."""

import logging
import socket
import threading
from datetime import datetime, timedelta

from django.db import Error, connection, models
from django.utils import timezone

from . import jobs
from .models import WorkerHeartbeat

logger = logging.getLogger(__name__)

# Jobs run inside the loop, so one that takes longer than this makes its worker look stale.
FRESH = timedelta(seconds=60)
_FORGET = timedelta(days=1)


class WorkerStatus(models.TextChoices):
    OK = "ok"
    STALE = "stale"  # The latest heartbeat is too old.
    MISSING = "missing"  # No worker has reported yet.
    UNKNOWN = "unknown"  # PostgreSQL, which holds the heartbeats, does not answer.


def name() -> str:
    """Compose gives each container its own host name."""
    return socket.gethostname()


def beat() -> None:
    WorkerHeartbeat.objects.update_or_create(worker=name(), defaults={"seen_at": timezone.now()})


def last_seen(worker: str | None = None) -> datetime | None:
    """The latest heartbeat of one worker, or of any."""
    beats = WorkerHeartbeat.objects.all()
    if worker is not None:
        beats = beats.filter(worker=worker)
    return beats.order_by("-seen_at").values_list("seen_at", flat=True).first()


def status_at(seen_at: datetime | None) -> WorkerStatus:
    if seen_at is None:
        return WorkerStatus.MISSING
    return WorkerStatus.OK if timezone.now() - seen_at <= FRESH else WorkerStatus.STALE


def turn(stop: threading.Event) -> None:
    """Run everything that is due, reporting in between."""
    beat()
    jobs.recover_abandoned()
    jobs.schedule_recurring()
    while not stop.is_set() and jobs.run_next():
        beat()


def run(stop: threading.Event, poll_seconds: float) -> None:
    """Repeat until told to stop. A running job finishes first."""
    logger.info("worker.started worker=%s", name())
    forgotten = False
    while not stop.is_set():
        try:
            if not forgotten:
                # Each new container has a new name, so old names pile up.
                WorkerHeartbeat.objects.filter(seen_at__lt=timezone.now() - _FORGET).delete()
                forgotten = True
            turn(stop)
        except Error as error:
            # PostgreSQL restarts and restores must not end the worker. The health check reports
            # it meanwhile, because no heartbeat arrives.
            logger.error("worker.database_unavailable error=%s", type(error).__name__)
            connection.close()
        stop.wait(poll_seconds)
    logger.info("worker.stopped worker=%s", name())
