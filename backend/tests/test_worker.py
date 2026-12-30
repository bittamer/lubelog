import io
import os
import signal
import subprocess
import sys
import threading
import time
from collections.abc import Callable, Iterator
from datetime import timedelta
from pathlib import Path
from typing import Any

import pytest
from django.contrib.sessions.models import Session
from django.core.management import call_command
from django.db import connection
from django.utils import timezone

from apps.operations import jobs, worker
from apps.operations.models import BackgroundJob, JobStatus, WorkerHeartbeat

BACKEND = Path(__file__).resolve().parent.parent


@pytest.fixture
def define(monkeypatch: pytest.MonkeyPatch) -> Callable[..., None]:
    """Replace the built-in jobs with one called "sample"."""

    def replace(run: Callable[[], object], **options: Any) -> None:
        monkeypatch.setattr(jobs, "JOBS", {"sample": jobs.Job(run, **options)})

    return replace


def run_once() -> None:
    call_command("run_worker", "--once", stdout=io.StringIO())


def make_due() -> None:
    BackgroundJob.objects.update(scheduled_for=timezone.now())


@pytest.mark.django_db
def test_a_job_runs_once_and_is_recorded(define: Callable[..., None]) -> None:
    ran: list[int] = []
    define(lambda: ran.append(1))
    jobs.enqueue("sample")
    run_once()
    run_once()
    assert ran == [1]
    job = BackgroundJob.objects.get()
    assert (job.status, job.attempts, job.error) == (JobStatus.SUCCEEDED, 1, "")
    assert job.started_at and job.finished_at and job.started_at <= job.finished_at


@pytest.mark.django_db
def test_a_job_waits_for_its_time_and_the_oldest_goes_first(define: Callable[..., None]) -> None:
    define(lambda: None)
    now = timezone.now()
    later = jobs.enqueue("sample", at=now + timedelta(hours=1))
    second = jobs.enqueue("sample", at=now - timedelta(minutes=1))
    first = jobs.enqueue("sample", at=now - timedelta(minutes=2))
    assert [jobs.run_next(), jobs.run_next(), jobs.run_next()] == [first, second, None]
    later.refresh_from_db()
    assert later.status == JobStatus.PENDING


def test_an_unknown_job_is_refused() -> None:
    with pytest.raises(ValueError, match="Unknown job"):
        jobs.enqueue("nothing")


@pytest.mark.django_db
def test_a_failing_job_is_retried_then_marked_failed(define: Callable[..., None]) -> None:
    def fail() -> None:
        raise RuntimeError("the disk is full")

    define(fail, max_attempts=2)
    jobs.enqueue("sample")
    run_once()
    job = BackgroundJob.objects.get()
    assert (job.status, job.attempts) == (JobStatus.PENDING, 1)
    assert job.error == "RuntimeError: the disk is full"
    assert job.scheduled_for > timezone.now()  # Not again in the same turn.

    make_due()
    run_once()
    job.refresh_from_db()
    assert (job.status, job.attempts) == (JobStatus.FAILED, 2)
    assert job.finished_at
    make_due()
    assert jobs.run_next() is None


@pytest.mark.django_db
def test_a_retry_that_works_clears_the_error(define: Callable[..., None]) -> None:
    outcomes = iter([RuntimeError("once"), None])

    def sometimes() -> None:
        if error := next(outcomes):
            raise error

    define(sometimes)
    jobs.enqueue("sample")
    run_once()
    make_due()
    run_once()
    job = BackgroundJob.objects.get()
    assert (job.status, job.attempts, job.error) == (JobStatus.SUCCEEDED, 2, "")


@pytest.mark.django_db(transaction=True)
def test_simultaneous_workers_share_the_queue_without_repeats(
    define: Callable[..., None],
) -> None:
    ran: list[str] = []
    together = threading.Barrier(4, timeout=10)

    def work() -> None:
        ran.append(threading.current_thread().name)
        together.wait()  # Passes only if four workers run four different jobs at once.

    define(work, max_attempts=1)
    for _ in range(8):
        jobs.enqueue("sample")

    def drain() -> None:
        try:
            while jobs.run_next():
                pass
        finally:
            connection.close()

    threads = [threading.Thread(target=drain) for _ in range(4)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    assert len(ran) == 8
    assert set(BackgroundJob.objects.values_list("status", "attempts")) == {
        (JobStatus.SUCCEEDED, 1)
    }


@pytest.mark.django_db(transaction=True)
def test_a_locked_row_is_skipped_rather_than_awaited(define: Callable[..., None]) -> None:
    define(lambda: None)
    first, second = jobs.enqueue("sample"), jobs.enqueue("sample")
    claimed: list[Any] = []

    def other_worker() -> None:
        try:
            claimed.append(jobs.run_next())
        finally:
            connection.close()

    from django.db import transaction

    with transaction.atomic():
        BackgroundJob.objects.select_for_update().get(pk=first.pk)
        thread = threading.Thread(target=other_worker)
        thread.start()
        thread.join(timeout=10)
        assert not thread.is_alive()
    assert claimed == [second]


@pytest.mark.django_db(transaction=True)
def test_a_job_is_taken_back_only_from_a_dead_worker(define: Callable[..., None]) -> None:
    started, finish = threading.Event(), threading.Event()

    def slow() -> None:
        started.set()
        finish.wait(10)

    define(slow)
    alive = jobs.enqueue("sample")

    def live_worker() -> None:
        jobs.run_next()
        connection.close()

    thread = threading.Thread(target=live_worker)
    thread.start()
    assert started.wait(10)
    # A worker that was killed leaves its row running, and nobody holds the lock.
    dead = BackgroundJob.objects.create(
        name="sample", status=JobStatus.RUNNING, attempts=1, scheduled_for=timezone.now()
    )
    assert jobs.recover_abandoned() == 1
    dead.refresh_from_db()
    alive.refresh_from_db()
    assert (dead.status, alive.status) == (JobStatus.PENDING, JobStatus.RUNNING)
    assert "worker stopped" in dead.error
    finish.set()
    thread.join()
    alive.refresh_from_db()
    assert alive.status == JobStatus.SUCCEEDED


@pytest.mark.django_db
def test_expired_sessions_are_cleared_daily() -> None:
    now = timezone.now()
    for key, expires in (("old", now - timedelta(days=1)), ("current", now + timedelta(days=1))):
        Session.objects.create(session_key=key, session_data="", expire_date=expires)
    run_once()
    assert [session.session_key for session in Session.objects.all()] == ["current"]

    run_once()  # Plans the next run and does not start it.
    runs = BackgroundJob.objects.filter(name="clear_sessions").order_by("id")
    done, planned = runs
    assert done.status == JobStatus.SUCCEEDED
    assert planned.status == JobStatus.PENDING
    assert done.finished_at
    assert planned.scheduled_for == done.finished_at + timedelta(days=1)
    run_once()
    assert runs.count() == 2


@pytest.mark.django_db(transaction=True)
def test_simultaneous_workers_plan_a_recurring_job_once() -> None:
    barrier = threading.Barrier(4)

    def plan() -> None:
        barrier.wait()
        try:
            jobs.schedule_recurring()
        finally:
            connection.close()

    threads = [threading.Thread(target=plan) for _ in range(4)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    # Backups are off until an administrator chooses a schedule, and copies until the deployment
    # names a destination.
    planned = set(jobs.JOBS) - {"back_up", "replicate"}
    assert sorted(BackgroundJob.objects.values_list("name", flat=True)) == sorted(planned)


@pytest.mark.django_db
def test_a_heartbeat_goes_stale() -> None:
    assert worker.status_at(worker.last_seen()) is worker.WorkerStatus.MISSING
    run_once()
    assert WorkerHeartbeat.objects.get().worker == worker.name()
    assert worker.status_at(worker.last_seen()) is worker.WorkerStatus.OK
    WorkerHeartbeat.objects.update(seen_at=timezone.now() - worker.FRESH - timedelta(seconds=1))
    assert worker.status_at(worker.last_seen()) is worker.WorkerStatus.STALE


@pytest.mark.django_db(transaction=True)
def test_a_long_job_does_not_make_its_worker_look_stale(
    define: Callable[..., None], monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(worker, "_BEAT_SECONDS", 0.05)
    long_ago = timezone.now() - timedelta(minutes=5)

    def reported(seconds: float) -> bool:
        WorkerHeartbeat.objects.update(seen_at=long_ago)
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            if worker.status_at(worker.last_seen()) is worker.WorkerStatus.OK:
                return True
            time.sleep(0.02)
        return False

    seen: list[bool] = []
    define(lambda: seen.append(reported(10)))
    jobs.enqueue("sample")
    run_once()
    assert seen == [True]
    assert not reported(0.3)  # Nobody vouches for a worker that has stopped.

    # A job that never ends is noticed.
    monkeypatch.setattr(worker, "_LONGEST_TURN", timedelta(0))
    define(lambda: seen.append(reported(0.3)))
    jobs.enqueue("sample")
    run_once()
    assert seen == [True, False]


@pytest.fixture
def process_env(transactional_db: None) -> dict[str, str]:
    """The environment for a separate process that uses this test's database."""
    return {
        **os.environ,
        "DJANGO_SETTINGS_MODULE": "tests.settings",
        "ODX_DB_NAME": connection.settings_dict["NAME"],
    }


def healthcheck(env: dict[str, str], **changes: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, "worker_healthcheck.py"],
        cwd=BACKEND,
        env=env | changes,
        capture_output=True,
        text=True,
    )


def test_the_healthcheck_needs_the_database_and_a_fresh_heartbeat(
    process_env: dict[str, str],
) -> None:
    assert "heartbeat missing" in healthcheck(process_env).stderr
    # Another container's heartbeat does not vouch for this one.
    WorkerHeartbeat.objects.create(worker="another", seen_at=timezone.now())
    assert healthcheck(process_env).returncode == 1
    worker.beat()
    assert healthcheck(process_env).returncode == 0
    WorkerHeartbeat.objects.update(seen_at=timezone.now() - timedelta(minutes=5))
    assert "heartbeat stale" in healthcheck(process_env).stderr
    down = healthcheck(process_env, ODX_DB_PORT="1")
    assert down.returncode == 1
    assert down.stderr.strip() == "unhealthy: database OperationalError"


@pytest.fixture
def running_worker(process_env: dict[str, str]) -> Iterator[subprocess.Popen[str]]:
    process = subprocess.Popen(
        [sys.executable, "manage.py", "run_worker", "--poll-seconds", "0.1"],
        cwd=BACKEND,
        env=process_env,
        stderr=subprocess.PIPE,
        text=True,
    )
    yield process
    process.kill()
    process.wait()


@pytest.mark.parametrize("number", [signal.SIGTERM, signal.SIGINT])
def test_the_worker_loops_until_a_signal_and_logs_no_secrets(
    running_worker: subprocess.Popen[str], process_env: dict[str, str], number: signal.Signals
) -> None:
    def wait_for(condition: Callable[[], bool]) -> None:
        deadline = time.monotonic() + 20
        while not condition():
            assert time.monotonic() < deadline
            time.sleep(0.05)

    done = BackgroundJob.objects.filter(name="clear_sessions", status=JobStatus.SUCCEEDED)
    wait_for(done.exists)
    jobs.enqueue("clear_sessions")  # Arrives while the worker is waiting.
    wait_for(lambda: done.count() == 2)
    running_worker.send_signal(number)
    _, log = running_worker.communicate(timeout=10)
    assert running_worker.returncode == 0
    for event in ("worker.started", "job.started", "job.finished", "worker.stopped"):
        assert event in log
    from django.conf import settings

    assert settings.SECRET_KEY not in log
    assert process_env["ODX_DB_PASSWORD"] not in log


def test_the_worker_outlives_a_database_outage(
    process_env: dict[str, str], monkeypatch: pytest.MonkeyPatch, caplog: Any
) -> None:
    from django.db import OperationalError

    stop = threading.Event()
    turns = iter([OperationalError("server closed the connection"), None])

    def turn(_: threading.Event) -> None:
        if error := next(turns):
            raise error
        stop.set()

    monkeypatch.setattr(worker, "turn", turn)
    worker.run(stop, 0)
    assert next(turns, "used up") == "used up"
    assert "worker.database_unavailable" in caplog.text
