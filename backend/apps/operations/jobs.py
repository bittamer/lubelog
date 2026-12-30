"""The PostgreSQL-backed job queue. PostgreSQL is the only broker, so a backup includes it."""

import logging
from collections.abc import Callable
from dataclasses import dataclass
from datetime import datetime, timedelta

from django.db import connection, transaction
from django.utils import timezone

from apps.accounts import sessions
from apps.notifications import delivery

from . import replication, schedule
from .models import BackgroundJob, JobStatus

logger = logging.getLogger(__name__)

_RUNNING_LOCK = 0x4F4458  # "ODX". Pairs with the job's id while a worker is running it.
RETRY_DELAY = timedelta(minutes=1)
KEEP_FINISHED = timedelta(days=14)
TRY_AGAIN = timedelta(days=1)  # At the latest, once a run of a rarer job failed for good.


@dataclass(frozen=True)
class Job:
    run: Callable[[], object]
    # A function where administrators choose. None means that nothing is planned.
    every: timedelta | Callable[[], timedelta | None] | None = None
    max_attempts: int = 3


def forget_finished() -> None:
    """A job that runs every few minutes would otherwise fill the table for good."""
    BackgroundJob.objects.filter(finished_at__lt=timezone.now() - KEEP_FINISHED).delete()


# Jobs must be safe to repeat. A worker that dies midway leaves the work for another attempt.
JOBS: dict[str, Job] = {
    "clear_sessions": Job(sessions.clear_expired, every=timedelta(days=1)),
    "clear_jobs": Job(forget_finished, every=timedelta(days=1)),
    "notify": Job(delivery.run, every=delivery.EVERY),
    "back_up": Job(schedule.run, every=schedule.every),
    # It decides itself when to try again, so every failure shows at once.
    replication.JOB: Job(replication.run, every=replication.every, max_attempts=1),
}


def enqueue(name: str, *, at: datetime | None = None) -> BackgroundJob:
    if name not in JOBS:
        raise ValueError(f"Unknown job: {name}")
    return BackgroundJob.objects.create(name=name, scheduled_for=at or timezone.now())


def schedule_recurring() -> None:
    """Plan the next run of every recurring job that has none open."""
    for name, job in JOBS.items():
        runs = BackgroundJob.objects.filter(name=name, recurring=True).order_by("-id")
        every = job.every() if callable(job.every) else job.every
        if every is None:
            if callable(job.every):  # Turned off since the next run was planned.
                runs.filter(status=JobStatus.PENDING).delete()
            continue
        finished = runs.exclude(finished_at=None).first()
        due = timezone.now()
        if finished and finished.finished_at:
            failed = finished.status == JobStatus.FAILED
            due = finished.finished_at + (min(every, TRY_AGAIN) if failed else every)
        if runs.filter(status__in=[JobStatus.PENDING, JobStatus.RUNNING]).exists():
            if callable(job.every) and finished:
                # The interval may have changed. A retry keeps its own time.
                runs.filter(status=JobStatus.PENDING, attempts=0).update(scheduled_for=due)
            continue
        BackgroundJob.objects.bulk_create(
            [BackgroundJob(name=name, recurring=True, scheduled_for=due)], ignore_conflicts=True
        )


def run_next() -> BackgroundJob | None:
    """Run the oldest due job in this process. Returns None when nothing is due."""
    job = _claim()
    if job is None:
        return None
    logger.info("job.started id=%s name=%s attempt=%s", job.pk, job.name, job.attempts)
    try:
        try:
            JOBS[job.name].run()
        except Exception as error:
            logger.exception("job.error id=%s name=%s", job.pk, job.name)
            _record_failure(job, f"{type(error).__name__}: {error}")
        else:
            job.status = JobStatus.SUCCEEDED
            job.error = ""
            job.finished_at = timezone.now()
            job.save()
    finally:
        _unlock(job)
    logger.info("job.finished id=%s name=%s status=%s", job.pk, job.name, job.status)
    return job


def recover_abandoned() -> int:
    """Put back jobs whose worker died. Its lock went with its PostgreSQL connection."""
    recovered = 0
    with transaction.atomic():
        running = BackgroundJob.objects.select_for_update(skip_locked=True).filter(
            status=JobStatus.RUNNING
        )
        for job in running:
            if not _try_lock(job):
                continue  # Its worker is alive.
            try:
                _record_failure(job, "The worker stopped before the job finished.")
            finally:
                _unlock(job)
            logger.warning("job.abandoned id=%s name=%s status=%s", job.pk, job.name, job.status)
            recovered += 1
    return recovered


def _claim() -> BackgroundJob | None:
    with transaction.atomic():
        job = (
            BackgroundJob.objects.select_for_update(skip_locked=True)
            .filter(status=JobStatus.PENDING, scheduled_for__lte=timezone.now())
            .order_by("scheduled_for", "id")
            .first()
        )
        if job is None:
            return None
        # Taken before the commit, so nobody can see a running job without its lock. The commit
        # does not release it.
        if not _try_lock(job):
            return None
        job.status = JobStatus.RUNNING
        job.attempts += 1
        job.started_at = timezone.now()
        job.finished_at = None
        job.save()
        return job


def _record_failure(job: BackgroundJob, error: str) -> None:
    definition = JOBS.get(job.name)
    now = timezone.now()
    job.error = error[:2000]
    if definition and job.attempts < definition.max_attempts:
        job.status = JobStatus.PENDING
        job.scheduled_for = now + RETRY_DELAY * job.attempts
    else:
        job.status = JobStatus.FAILED
        job.finished_at = now
    job.save()


def _try_lock(job: BackgroundJob) -> bool:
    with connection.cursor() as cursor:
        cursor.execute("SELECT pg_try_advisory_lock(%s, %s)", [_RUNNING_LOCK, job.pk % 2**31])
        return bool(cursor.fetchone()[0])


def _unlock(job: BackgroundJob) -> None:
    with connection.cursor() as cursor:
        cursor.execute("SELECT pg_advisory_unlock(%s, %s)", [_RUNNING_LOCK, job.pk % 2**31])
