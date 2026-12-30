"""Whether a version can take over an installation, asked before anything changes.

tools/rehearse-upgrade.sh covers the upgrade itself with real images."""

import shutil
from collections import namedtuple
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import pytest
from django.core.management import CommandError, call_command
from django.db import connection
from django.db.migrations.recorder import MigrationRecorder
from django.utils import timezone

from apps.operations import replication
from apps.operations.models import BackgroundJob, BackupCopy, CopyState, JobStatus

from .fake_s3 import FOLDER, FakeS3, Stored

pytestmark = pytest.mark.django_db(transaction=True)
NAME = "odometrix-scheduled-20200101T000000Z.tar.gz"
Usage = namedtuple("Usage", "total used free")


@pytest.fixture
def s3(settings: Any, monkeypatch: pytest.MonkeyPatch) -> Iterator[FakeS3]:
    """An installation whose one backup was copied to the destination."""
    settings.REPLICATE_BACKUPS = True
    for folder in (settings.BACKUP_ROOT, settings.MEDIA_ROOT):
        Path(folder).mkdir(parents=True, exist_ok=True)
    BackupCopy.objects.create(
        name=NAME, sha256="a" * 64, state=CopyState.COPIED, copied_at=timezone.now()
    )
    with FakeS3() as fake:
        for name, value in fake.environ.items():
            monkeypatch.setenv(name, value)
        fake.objects[f"{FOLDER}/{NAME}"] = Stored(b"synthetic", "a" * 64)
        yield fake


def check(capsys: pytest.CaptureFixture[str], *args: str) -> tuple[bool, str]:
    try:
        call_command("check_upgrade", *args)
    except CommandError:
        return False, capsys.readouterr().out
    return True, capsys.readouterr().out


def test_a_ready_installation_may_be_upgraded(
    s3: FakeS3, capsys: pytest.CaptureFixture[str]
) -> None:
    passed, said = check(capsys)
    assert passed, said
    assert "FAIL" not in said
    assert "Migrations to run: 0" in said


def test_it_names_the_migrations_to_run_and_runs_none(
    s3: FakeS3, capsys: pytest.CaptureFixture[str]
) -> None:
    recorder = MigrationRecorder(connection)
    recorder.record_unapplied("operations", "0003_backup_copies")
    try:
        passed, said = check(capsys)
        assert passed, said
        assert "Migrations to run: 1\n        operations.0003_backup_copies" in said
        assert ("operations", "0003_backup_copies") not in recorder.applied_migrations()
    finally:
        recorder.record_applied("operations", "0003_backup_copies")


def test_an_older_version_cannot_take_over(s3: FakeS3, capsys: pytest.CaptureFixture[str]) -> None:
    recorder = MigrationRecorder(connection)
    recorder.record_applied("operations", "0999_from_the_future")
    try:
        passed, said = check(capsys)
    finally:
        recorder.record_unapplied("operations", "0999_from_the_future")
    assert not passed
    assert "The database is newer" in said
    assert "operations.0999_from_the_future" in said


@pytest.mark.parametrize("problem", ["off", "waiting", "failing"])
def test_backups_have_to_be_copied_elsewhere(
    s3: FakeS3, settings: Any, capsys: pytest.CaptureFixture[str], problem: str
) -> None:
    if problem == "off":
        settings.REPLICATE_BACKUPS = False
    elif problem == "waiting":
        BackupCopy.objects.create(name="another.tar.gz")
    else:
        now = timezone.now()
        BackgroundJob.objects.create(
            name=replication.JOB,
            recurring=True,
            status=JobStatus.FAILED,
            scheduled_for=now,
            finished_at=now,
        )
    passed, said = check(capsys)
    assert not passed
    assert "FAIL  Every backup was copied off this server" in said


@pytest.mark.parametrize("problem", ["silent", "refusing", "empty", "unrelated", "mismatch"])
def test_the_destination_has_to_answer_and_stays_unnamed(
    s3: FakeS3, capsys: pytest.CaptureFixture[str], problem: str
) -> None:
    if problem == "silent":
        s3.close()
    elif problem == "empty":
        s3.objects.clear()
    elif problem == "unrelated":
        s3.objects[f"{FOLDER}/other.tar.gz"] = s3.objects.pop(f"{FOLDER}/{NAME}")
    elif problem == "mismatch":
        s3.objects[f"{FOLDER}/{NAME}"] = Stored(b"synthetic", "b" * 64)
    else:
        s3.refuse["list"] = (403, "AccessDenied")
    passed, said = check(capsys)
    assert not passed
    assert "FAIL  The destination answers and has backups" in said
    for value in s3.environ.values():
        assert value not in said


def test_a_full_disk_stops_an_upgrade(
    s3: FakeS3, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    gib = 1024**3
    monkeypatch.setattr(shutil, "disk_usage", lambda _: Usage(9 * gib, 7 * gib, 2 * gib))
    assert check(capsys)[0]
    passed, said = check(capsys, "--keep-free=2")
    assert not passed
    assert said.count("has room for a recovery point and for going back. It needs 2.") == 2
