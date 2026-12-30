"""The private files that database rows name, for backing up and restoring them.

Every file has a name the server chose once and never uses for other contents. It is written before
the commit that names it and deleted after the commit that forgets it. A snapshot of the database
therefore names only files that were there, and one that is gone was removed since.
"""

import hashlib
import os
import re
import shutil
import tempfile
from collections.abc import Iterable, Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

from django.apps import apps
from django.conf import settings
from django.db import connection, models

# Relative, and no part begins with a dot. Nothing can leave the directory or meet _STAGING.
NAME = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_.-]*(?:/[A-Za-z0-9_][A-Za-z0-9_.-]*)*")
_STAGING = ".restore-"


class BackupError(Exception):
    """A backup or restore stopped. The message is for the operator."""


class Changed(Exception):
    """A file was removed after the snapshot that names it. Take a new snapshot."""


def root() -> Path:
    return Path(settings.MEDIA_ROOT)


def columns() -> list[tuple[str, str]]:
    """Table and column of every field that names a file. A new model needs no change here."""
    return sorted(
        {
            (model._meta.db_table, str(field.column))
            for model in apps.get_models()
            for field in model._meta.concrete_fields
            if isinstance(field, models.FileField)
        }
    )


def referenced() -> set[str]:
    """Every file the database names, as the current transaction sees it."""
    names: set[str] = set()
    quote = connection.ops.quote_name
    with connection.cursor() as cursor:
        for table, column in columns():
            cursor.execute(
                f"SELECT {quote(column)} FROM {quote(table)} WHERE {quote(column)} <> ''"  # noqa: S608
            )
            names.update(name for (name,) in cursor.fetchall())
    return names


def fingerprint(path: Path) -> dict[str, Any]:
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
        return {"bytes": os.fstat(stream.fileno()).st_size, "sha256": digest}


def private_path(name: str) -> Path:
    """Never follow a media link or replace a directory with an archived file."""
    path = root() / name
    if path.resolve() != root().resolve() / name or (path.exists() and not path.is_file()):
        raise BackupError(f"Expected a regular private file at {name}.")
    return path


def describe(names: Iterable[str]) -> tuple[dict[str, dict[str, Any]], list[str]]:
    """Size and checksum of each file, and the names whose file was lost before this backup."""
    files: dict[str, dict[str, Any]] = {}
    missing: list[str] = []
    for name in sorted(names):
        if not NAME.fullmatch(name):
            raise BackupError("The database names a private file in a way no backup can hold.")
        try:
            files[name] = fingerprint(private_path(name))
        except FileNotFoundError:
            missing.append(name)
        except OSError as error:
            raise BackupError(f"Could not read a private file: {error.strerror}.") from error
    if missing and not root().is_dir():
        raise BackupError(f"The media directory {root()} does not exist.")
    if not referenced().issuperset(missing):
        raise Changed
    return files, missing


def stored() -> set[str]:
    """Every file in the media directory, whether or not a row names it."""
    found: set[str] = set()
    for directory, folders, files in os.walk(root()):
        folders[:] = [name for name in folders if not name.startswith(_STAGING)]
        found.update((Path(directory) / name).relative_to(root()).as_posix() for name in files)
    return found


@contextmanager
def staging() -> Iterator[Path]:
    """A private directory on the same disk as the media, so that files move in by renaming."""
    try:
        root().mkdir(mode=0o700, parents=True, exist_ok=True)
        for left_over in root().glob(f"{_STAGING}*"):  # A restore was killed.
            if any(left_over.glob(".aside-*/*")):
                raise BackupError(
                    f"An interrupted restore left original files in {left_over}. "
                    "Move that directory to safety before retrying."
                )
            shutil.rmtree(left_over)
        directory = tempfile.TemporaryDirectory(prefix=_STAGING, dir=root())
    except OSError as error:
        raise BackupError(f"Could not write to {root()}: {error.strerror}.") from error
    with directory as path:
        yield Path(path)


class Placement:
    """Moves unpacked files to where rows expect them, and back if the restore stops.

    Files the backup does not mention stay. They may be the only copy, and no address serves them.
    """

    def __init__(self, staged: Path, files: dict[str, dict[str, Any]]) -> None:
        self._staged = staged
        self._files = files
        self._aside = Path(tempfile.mkdtemp(prefix=".aside-", dir=staged))
        self._folders: list[Path] = []
        self._added: list[Path] = []
        self._replaced: list[tuple[Path, Path]] = []

    def place(self) -> None:
        try:
            for name, expected in self._files.items():
                target = private_path(name)
                if target.is_file() and fingerprint(target) == expected:
                    continue
                self._make_folder(target.parent)
                if os.path.lexists(target):
                    kept = self._aside / str(len(self._replaced))
                    target.rename(kept)
                    self._replaced.append((kept, target))
                (self._staged / name).rename(target)
                self._added.append(target)
            changed = {target.parent for target in self._added}
            for folder in changed | {folder.parent for folder in self._folders}:
                sync(folder)
        except OSError as error:
            raise BackupError(f"Could not write private files: {error.strerror}.") from error

    def undo(self) -> None:
        for target in reversed(self._added):
            target.unlink(missing_ok=True)
        for kept, target in reversed(self._replaced):
            kept.rename(target)
        for folder in reversed(self._folders):
            folder.rmdir()

    def _make_folder(self, folder: Path) -> None:
        if folder.is_dir():
            return
        self._make_folder(folder.parent)
        folder.mkdir(mode=0o700)
        self._folders.append(folder)


def sync(folder: Path) -> None:
    descriptor = os.open(folder, os.O_RDONLY)
    try:
        os.fsync(descriptor)
    finally:
        os.close(descriptor)
