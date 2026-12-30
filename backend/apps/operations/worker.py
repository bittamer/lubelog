"""The worker process: a loop over the job queue, and the heartbeat that shows it is alive."""

import logging
import socket
import threading
import time
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import datetime, timedelta

from django.db import Error, connection, models
from django.utils import timezone

from . import jobs
from .models import WorkerHeartbeat

logger = logging.getLogger(__name__)

FRESH = timedelta(seconds=60)
# Jobs run inside the loop. A backup may take longer than FRESH, so a thread reports meanwhile. It
# gives up after a while, so that a worker stuck in a job looks stale in the end.
_BEAT_SECONDS = 20.0
_LONGEST_TURN = timedelta(hours=2)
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
    with _beating():
        while not stop.is_set() and jobs.run_next():
            beat()


@contextmanager
def _beating() -> Iterator[None]:
    """Report from another thread, which has a database connection of its own."""
    done = threading.Event()
    until = time.monotonic() + _LONGEST_TURN.total_seconds()

    def report() -> None:
        while not done.wait(_BEAT_SECONDS) and time.monotonic() < until:
            try:
                beat()
            except Error as error:
                logger.error("worker.database_unavailable error=%s", type(error).__name__)
            finally:
                connection.close()

    thread = threading.Thread(target=report, name="heartbeat", daemon=True)
    thread.start()
    try:
        yield
    finally:
        done.set()
        thread.join()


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
