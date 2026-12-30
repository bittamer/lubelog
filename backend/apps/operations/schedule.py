"""Backups the worker makes by itself, and how long it keeps them."""

import logging
import re
import shutil
from datetime import timedelta
from pathlib import Path

from django.conf import settings
from django.utils import timezone

from . import backups, installation
from .models import BackupSchedule

logger = logging.getLogger(__name__)

EVERY: dict[str, timedelta] = {
    BackupSchedule.DAILY: timedelta(days=1),
    BackupSchedule.WEEKLY: timedelta(days=7),
}
# Only names like these are ever deleted. An operator's own files in the same directory are not.
_SCHEDULED = re.compile(r"odometrix-scheduled-\d{8}T\d{6}Z\.tar\.gz")
_UNFINISHED = ".scheduled-"


def every() -> timedelta | None:
    """The interval an administrator chose, or None while backups are off."""
    return EVERY.get(installation.current().backup_schedule)


def run() -> None:
    """Make a complete backup, then delete the oldest ones over the limit."""
    folder = Path(settings.BACKUP_ROOT)
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    # Only one of these runs at a time, so another one was killed.
    for left_over in folder.glob(f"{_UNFINISHED}*"):
        shutil.rmtree(left_over)
    archive = folder / f"odometrix-scheduled-{timezone.now():%Y%m%dT%H%M%SZ}.tar.gz"
    media = backups.create_complete(archive, prefix=_UNFINISHED)["media"]
    logger.info(
        "backup.created file=%s bytes=%s private_files=%s",
        archive.name,
        archive.stat().st_size,
        len(media["files"]),
    )
    if media["missing"]:
        logger.warning("backup.files_missing count=%s", len(media["missing"]))
    prune(archive, installation.current().backup_keep)


def prune(newest: Path, keep: int) -> None:
    """Delete scheduled backups beyond the limit, never the newest one.

    If files were lost, the backups made since lack them too. The latest one without a gap then
    stays as well, or the limit would soon delete the last copy.
    """
    older = sorted(
        (p for p in newest.parent.iterdir() if _SCHEDULED.fullmatch(p.name) and p != newest),
        reverse=True,
    )
    kept = [newest, *older[: keep - 1]]
    surplus = older[keep - 1 :]
    if not any(_is_whole(archive) for archive in kept):
        whole = next((archive for archive in surplus if _is_whole(archive)), None)
        surplus = [archive for archive in surplus if archive != whole]
    for archive in surplus:
        try:
            archive.unlink()
        except OSError as error:  # The new backup is good. The next run tries this again.
            logger.error("backup.not_deleted file=%s error=%s", archive.name, error.strerror)
        else:
            logger.info("backup.deleted file=%s", archive.name)


def _is_whole(archive: Path) -> bool:
    try:
        return not backups.read_manifest(archive)["media"]["missing"]
    except (backups.BackupError, KeyError):
        return False
