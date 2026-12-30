"""Copies of complete backups away from this server, and getting them back.

The worker sends each scheduled backup in parts and then reads all of it back. It notes how far it
got, so that an outage or a restart costs one part at most. It works in short turns, because the
other jobs wait meanwhile. Nothing here deletes an archive, neither here nor there.
See docs/adr/0045-replication.md.
"""

import hashlib
import logging
import os
import re
import shutil
import tempfile
import time
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import timedelta
from itertools import takewhile
from pathlib import Path
from typing import IO, Any

from django.conf import settings
from django.db import connection, models
from django.db.models import Max
from django.utils import timezone

from . import backups, media, schedule
from .backups import BackupError
from .models import BackgroundJob, BackupCopy, CopyState, JobStatus
from .remote import Destination, NotThere, RemoteError

logger = logging.getLogger(__name__)

JOB = "replicate"
# How long one run may take before the other jobs get their turn. One part always gets through.
BUDGET_SECONDS = 60
CONTINUE, LOOK_AGAIN = timedelta(seconds=5), timedelta(minutes=5)
FIRST_RETRY, LONGEST_RETRY = timedelta(minutes=1), timedelta(hours=1)
_PART = 8 * 1024 * 1024  # S3 wants at least 5 MiB, except for the last one.
_MOST_PARTS = 10_000
_READS = 4  # Attempts for each piece of a download. Nobody else would try again.
_LOCK = 0x4F445843  # "ODXC". Only one process sends at a time.
_UNFINISHED = ".copy-"
_NAME = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_.-]{0,190}\.tar\.gz")


class ReplicationStatus(models.TextChoices):
    OFF = "off"
    WAITING = "waiting"  # Something has yet to be copied, or there was nothing to copy so far.
    OK = "ok"  # Every backup it knows of was copied and read back.
    FAILING = "failing"  # The latest attempt failed. The worker tries again by itself.


def status() -> dict[str, Any]:
    """What the web process can say. It knows neither the destination nor the archives."""
    waiting = BackupCopy.objects.filter(copied_at=None).count()
    last: Any = BackupCopy.objects.aggregate(last=Max("copied_at"))["last"]
    now = ReplicationStatus.OK
    if not settings.REPLICATE_BACKUPS:
        now = ReplicationStatus.OFF
    elif _failures():
        now = ReplicationStatus.FAILING
    elif waiting or last is None:
        now = ReplicationStatus.WAITING
    return {"status": now, "waiting": waiting, "last_copied_at": last}


# The worker's job


def every() -> timedelta | None:
    """Soon while there is something to send, and ever later while it fails."""
    if not settings.REPLICATE_BACKUPS:
        return None
    if failures := _failures():
        wait: timedelta = min(FIRST_RETRY * 2 ** (failures - 1), LONGEST_RETRY)
        return wait
    return CONTINUE if _waiting() else LOOK_AGAIN


def run() -> None:
    """Continue with the newest backup that has no copy yet, then the next one."""
    deadline = time.monotonic() + BUDGET_SECONDS
    waiting = _waiting()
    for archive in waiting:
        BackupCopy.objects.get_or_create(name=archive.name)
    destination = Destination()
    refused = 0
    with _alone() as alone:
        if not alone:
            return  # An operator is sending one by hand.
        for archive in waiting:
            try:
                if not _copy(destination, archive, deadline):
                    return
            except FileNotFoundError:
                continue  # Retention was faster. The next run forgets it.
            except BackupError as error:  # The others may still be fine.
                logger.error("backup.not_copied file=%s error=%s", archive.name, error)
                refused += 1
        _forget_deleted(destination)
    if refused:
        raise BackupError(f"Backups that could not be copied: {refused}. See above.")


def _failures() -> int:
    """How many runs in a row failed until now."""
    finished = BackgroundJob.objects.filter(name=JOB, recurring=True).exclude(finished_at=None)
    latest = finished.order_by("-id").values_list("status", flat=True)[:10]
    return len(list(takewhile(lambda status: status == JobStatus.FAILED, latest)))


def _waiting() -> list[Path]:
    """Scheduled backups without a copy, and others somebody began to send. Newest first."""
    folder = Path(settings.BACKUP_ROOT)
    if not folder.is_dir():
        return []
    known = dict(BackupCopy.objects.values_list("name", "state"))
    names = [
        path.name
        for path in folder.iterdir()
        if known.get(path.name, "") != CopyState.COPIED
        and (path.name in known or schedule.is_scheduled(path.name))
    ]
    return [folder / name for name in sorted(names, key=_age, reverse=True)]


def _age(name: str) -> tuple[bool, str]:
    """Somebody waits for what was sent by hand. The names of the others hold their time."""
    return (not schedule.is_scheduled(name), name)


def _forget_deleted(destination: Destination) -> None:
    """Retention or somebody deleted a backup before its copy was complete."""
    folder = Path(settings.BACKUP_ROOT)
    for copy in BackupCopy.objects.filter(copied_at=None):
        if (folder / copy.name).exists():
            continue
        if copy.upload_id:
            try:
                destination.abandon(copy.name, copy.upload_id)
            except RemoteError as error:  # Then its parts stay there, and nothing else is lost.
                logger.warning("backup.parts_left_over file=%s error=%s", copy.name, error)
        copy.delete()
        logger.warning("backup.deleted_before_copy file=%s", copy.name)


# Sending one archive


def send(archive: Path) -> BackupCopy:
    """Copy one archive now, however long it takes. For an operator."""
    folder = Path(settings.BACKUP_ROOT)
    if archive.resolve().parent != folder.resolve():
        raise BackupError(f"Put the archive into {folder} first, so that the worker finds it too.")
    if not _NAME.fullmatch(archive.name):
        raise BackupError(
            "Give the archive a name of letters, digits, dots, dashes and underscores that ends "
            "in .tar.gz."
        )
    if not archive.is_file():
        raise BackupError(f"{archive} does not exist.")
    destination = Destination()
    while True:
        with _alone() as alone:
            if alone:
                copy, _ = BackupCopy.objects.get_or_create(name=archive.name)
                if copy.state == CopyState.COPIED:
                    # A manual retry may follow local replacement or remote deletion.
                    if media.fingerprint(archive)["sha256"] != copy.sha256:
                        raise BackupError("This name was used for another backup. Use a new name.")
                    copy.copied_at = None
                    _move(copy, CopyState.WAITING)
                try:
                    if _copy(destination, archive, None):
                        copy.refresh_from_db()
                        return copy
                except BackupError:
                    if not schedule.is_scheduled(copy.name):  # The worker could not do it either.
                        BackupCopy.objects.filter(pk=copy.pk, state=CopyState.WAITING).delete()
                    raise
        time.sleep(2)  # Another sender has the lock, or an upload expired.


@contextmanager
def _alone() -> Iterator[bool]:
    with connection.cursor() as cursor:
        cursor.execute("SELECT pg_try_advisory_lock(%s)", [_LOCK])
        alone = bool(cursor.fetchone()[0])
    try:
        yield alone
    finally:
        if alone:
            with connection.cursor() as cursor:
                cursor.execute("SELECT pg_advisory_unlock(%s)", [_LOCK])


def _copy(destination: Destination, archive: Path, deadline: float | None) -> bool:
    """Take one archive as far as time allows. True once its copy was read back in full."""
    copy = BackupCopy.objects.get(name=archive.name)
    with archive.open("rb") as stream:
        if not copy.sha256 or os.fstat(stream.fileno()).st_size != copy.bytes:
            _examine(copy, archive)
        while copy.state != CopyState.COPIED:
            if copy.state == CopyState.SENDING:
                on = _send_parts(destination, copy, stream, deadline)
            elif copy.state == CopyState.CHECKING:
                on = _read_back(destination, copy, archive, stream, deadline)
            else:
                on = _begin(destination, copy)
            if not on:
                return False
    logger.info("backup.copied file=%s bytes=%s", copy.name, copy.bytes)
    return True


def _examine(copy: BackupCopy, archive: Path) -> None:
    """Send only what could be restored. It may have been damaged since it was made."""
    folder = archive.parent
    for left_over in folder.glob(f"{_UNFINISHED}*"):  # Whoever made it was killed.
        shutil.rmtree(left_over)
    with tempfile.TemporaryDirectory(prefix=_UNFINISHED, dir=folder) as work:
        if not backups.verify(archive, Path(work)).is_complete:
            raise BackupError("Only complete backups are copied. This one lacks private files.")
    found = media.fingerprint(archive)
    copy.bytes, copy.sha256 = found["bytes"], found["sha256"]
    _move(copy, CopyState.WAITING)


def _move(copy: BackupCopy, state: CopyState, *, upload_id: str = "") -> None:
    copy.state, copy.upload_id, copy.checked_bytes = state, upload_id, 0
    copy.save()


def _begin(destination: Destination, copy: BackupCopy) -> bool:
    found = destination.find(copy.name)
    if found and found.sha256 != copy.sha256:
        raise BackupError(
            "The destination has another archive of this name. It was not replaced. Give each "
            "installation a prefix of its own."
        )
    if found and copy.state != CopyState.DAMAGED:
        # Sent before, but the answer was lost, or this database is older than the copy.
        _move(copy, CopyState.CHECKING)
        return True
    _move(copy, CopyState.SENDING, upload_id=destination.begin(copy.name, copy.sha256))
    return True


def _send_parts(
    destination: Destination, copy: BackupCopy, stream: IO[bytes], deadline: float | None
) -> bool:
    size = max(_PART, -(-copy.bytes // _MOST_PARTS))
    etags: list[str] = []
    sent = False
    try:
        arrived = destination.parts(copy.name, copy.upload_id)
        for number, start in enumerate(range(0, copy.bytes, size), 1):
            length = min(size, copy.bytes - start)
            etag, there = arrived.get(number, ("", 0))
            if there != length:
                if sent and _late(deadline):
                    return False
                etag = destination.send(
                    copy.name, copy.upload_id, number, _piece(stream, start, length)
                )
                sent = True
            etags.append(etag)
        destination.finish(copy.name, copy.upload_id, etags)
    except NotThere:
        # Given up by the destination, or finished although the answer was lost. Look again.
        _move(copy, CopyState.WAITING)
        return False
    _move(copy, CopyState.CHECKING)
    return True


def _read_back(
    destination: Destination,
    copy: BackupCopy,
    archive: Path,
    stream: IO[bytes],
    deadline: float | None,
) -> bool:
    """Compare every byte with the archive here. Only then does it count as a copy."""
    found = destination.find(copy.name)
    if found is None:
        _move(copy, CopyState.WAITING)
        return False
    same, read = found.bytes == copy.bytes, False
    while same and copy.checked_bytes < copy.bytes:
        if read and _late(deadline):
            return False
        length = min(_PART, copy.bytes - copy.checked_bytes)
        content = destination.read(copy.name, copy.checked_bytes, length)
        same, read = content == _piece(stream, copy.checked_bytes, length), True
        if same:
            copy.checked_bytes += length
            copy.save(update_fields=["checked_bytes"])
    if media.fingerprint(archive) != {"bytes": copy.bytes, "sha256": copy.sha256}:
        copy.sha256 = ""
        _move(copy, CopyState.DAMAGED)
        raise BackupError("The archive changed while it was copied.")
    if not same:
        _move(copy, CopyState.DAMAGED)
        raise RemoteError("The copy differs from its archive. The next attempt replaces it.")
    copy.copied_at = timezone.now()
    _move(copy, CopyState.COPIED)
    return True


def _late(deadline: float | None) -> bool:
    return deadline is not None and time.monotonic() >= deadline


def _piece(stream: IO[bytes], start: int, length: int) -> bytes:
    stream.seek(start)
    content = stream.read(length)
    if len(content) != length:
        raise BackupError("The archive became shorter while it was copied.")
    return content


# Getting one back. None of this needs a database or an archive on this server.


def latest(destination: Destination) -> str:
    """The newest scheduled backup. Other names do not tell their age."""
    names = [found.name for found in destination.archives() if schedule.is_scheduled(found.name)]
    if not names:
        raise BackupError("The destination has no scheduled backup under this prefix.")
    return max(names)


def fetch(destination: Destination, name: str, output: Path) -> dict[str, Any]:
    """Write a new archive with what the destination has. It gets its name once it was checked."""
    found = destination.find(name)
    if found is None:
        raise BackupError("The destination has no backup of that name under this prefix.")
    with backups.new_archive(output, ".fetch-") as work:
        backups.require_space(work, found.bytes)
        partial, digest = work / backups.PARTIAL, hashlib.sha256()
        with os.fdopen(os.open(partial, os.O_CREAT | os.O_WRONLY, 0o600), "wb") as stream:
            for start in range(0, found.bytes, _PART):
                content = _patiently(destination, name, start, min(_PART, found.bytes - start))
                digest.update(content)
                stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        if found.sha256 and digest.hexdigest() != found.sha256:
            raise BackupError("The copy does not match the checksum noted when it was sent.")
        (work / "check").mkdir()
        return backups.verify(partial, work / "check").manifest


def _patiently(destination: Destination, name: str, start: int, length: int) -> bytes:
    for attempt in range(1, _READS):
        try:
            return destination.read(name, start, length)
        except NotThere:
            raise
        except RemoteError:
            time.sleep(2**attempt)
    return destination.read(name, start, length)
