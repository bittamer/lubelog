"""Backup archives: complete ones with every private file, and older ones of the database alone.

An archive is a gzipped tar. The manifest comes first and describes and checksums everything else:
a pg_dump of the database and, in a complete backup, each file below media/. Deployment secrets
never enter it. Accounts do, with their password hashes, so archives are created readable by their
owner only. See docs/adr/0040-complete-archives.md.
"""

import gzip
import hashlib
import json
import os
import re
import shutil
import subprocess
import tarfile
import tempfile
import zlib
from collections.abc import Iterator
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path
from typing import IO, Any

from django.apps import apps
from django.conf import settings
from django.core.management import call_command
from django.db import connection, transaction
from django.db.migrations.executor import MigrationExecutor
from django.db.migrations.loader import MigrationLoader
from django.db.migrations.recorder import MigrationRecorder
from django.utils import timezone

from . import configuration, media
from .configuration import BackupScope
from .media import BackupError as BackupError
from .models import WorkerHeartbeat

FORMATS = {BackupScope.DATABASE_ONLY.value: 1, BackupScope.COMPLETE.value: 2}
MANIFEST = "manifest.json"
DUMP = "database.dump"
MEDIA = "media/"
_TABLE = re.compile(r"[a-z_][a-z0-9_]*")
_COLUMN = re.compile(r"[a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*")
_SHA256 = re.compile(r"[0-9a-f]{64}")
_CHUNK = 1024 * 1024
_MAX_MANIFEST_BYTES = 64 * 1024 * 1024  # About 300,000 private files.
_SNAPSHOTS = 5


@dataclass(frozen=True)
class Verified:
    """An archive that passed every check, unpacked."""

    manifest: dict[str, Any]
    dump: Path
    media: Path | None = None

    @property
    def is_complete(self) -> bool:
        return bool(self.manifest["scope"] == BackupScope.COMPLETE)


def create(output: Path) -> dict[str, Any]:
    """Write a new archive of the database alone."""
    with _new_archive(output, ".backup-") as work:
        manifest, _ = _dump(work / DUMP, BackupScope.DATABASE_ONLY)
        _pack(work, manifest)
    return manifest


def create_complete(output: Path, *, prefix: str = ".backup-") -> dict[str, Any]:
    """Write a new archive of the database and every private file it names.

    People keep working meanwhile. If they remove a file that the snapshot still names, this starts
    again from a new snapshot, so that the archive never lacks a file without saying so.
    """
    executor = MigrationExecutor(connection)
    if executor.migration_plan(executor.loader.graph.leaf_nodes()):
        # A table this version expects may be missing, and with it the names of its files.
        raise BackupError(
            f"The database is older than Odometrix {settings.VERSION}. Make the backup with the "
            "version that used it last, or run migrate first. Nothing was written."
        )
    for _ in range(_SNAPSHOTS):
        try:
            with _new_archive(output, prefix) as work:
                manifest, names = _dump(work / DUMP, BackupScope.COMPLETE)
                files, missing = media.describe(names)
                manifest["media"] = {
                    "columns": [f"{table}.{column}" for table, column in media.columns()],
                    "files": files,
                    "missing": missing,
                }
                manifest["configuration"] = configuration.public()
                manifest["secrets_to_supply"] = configuration.configured_secrets()
                dump = manifest["dump"]["bytes"]
                _require_space(work, sum(file["bytes"] for file in files.values()) + 2 * dump)
                _pack(work, manifest)
                # Nothing counts as a backup before it was read back.
                (work / "check").mkdir()
                verify(work / _PARTIAL, work / "check")
            return manifest
        except media.Changed:
            continue
    raise BackupError("Files kept being removed during the backup. Nothing was written. Try again.")


_PARTIAL = "archive"


@contextmanager
def _new_archive(output: Path, prefix: str) -> Iterator[Path]:
    """A private directory in which to _pack. The archive gets its name only if all went well."""
    if output.exists():
        raise BackupError(f"{output} already exists. Nothing was written.")
    if not output.parent.is_dir():
        raise BackupError(f"{output.parent} is not a directory. Nothing was written.")
    try:
        with tempfile.TemporaryDirectory(prefix=prefix, dir=output.parent) as directory:
            work = Path(directory)
            yield work
            os.link(work / _PARTIAL, output)  # Unlike a rename, this never replaces a file.
            media.sync(output.parent)
    except OSError as error:
        raise BackupError(f"Could not write {output}: {error.strerror}.") from error


def _pack(work: Path, manifest: dict[str, Any]) -> None:
    (work / MANIFEST).write_text(json.dumps(manifest, indent=2) + "\n")
    partial = work / _PARTIAL
    # The dump and the photos are compressed already.
    with (
        os.fdopen(os.open(partial, os.O_CREAT | os.O_WRONLY, 0o600), "wb") as raw,
        gzip.GzipFile(fileobj=raw, mode="wb", compresslevel=1, filename="") as zipped,
        tarfile.open(fileobj=zipped, mode="w") as archive,
    ):
        _add(archive, MANIFEST, work / MANIFEST)
        _add(archive, DUMP, work / DUMP)
        for name in manifest.get("media", {}).get("files", ()):
            try:
                _add(archive, MEDIA + name, media.private_path(name))
            except FileNotFoundError as error:
                raise media.Changed from error
    with partial.open("rb") as stream:
        os.fsync(stream.fileno())


def _add(archive: tarfile.TarFile, name: str, path: Path) -> None:
    """Add a file without the names and numbers of the operating system account."""
    with path.open("rb") as stream:
        found = os.fstat(stream.fileno())
        member = tarfile.TarInfo(name)
        member.size, member.mtime, member.mode = found.st_size, int(found.st_mtime), 0o600
        archive.addfile(member, stream)


def verify(source: Path, work: Path, files: Path | None = None) -> Verified:
    """Check an archive completely without touching any database.

    The dump is unpacked into work, and private files below files. Without it they are read and
    compared but not kept.
    """
    with _open(source) as archive:
        members = archive.getmembers()
        names = [member.name for member in members]
        # Sparse files, links and devices are no plain files. tarfile calls the first one regular.
        plain = all(m.type in {tarfile.REGTYPE, tarfile.AREGTYPE} for m in members)
        manifest = None
        if MANIFEST in names and plain:
            manifest = _read_manifest(archive, archive.getmember(MANIFEST))
        if manifest is None or sorted(names) != sorted([MANIFEST, *_contents(manifest)]):
            raise BackupError(
                "The archive does not hold exactly a manifest and a dump, with the private files "
                "that the manifest lists."
            )
        contents = _contents(manifest)
        _require_space(work, manifest["dump"]["bytes"])
        if files is not None:
            total = sum(entry["bytes"] for entry in contents.values())
            _require_space(files, total - manifest["dump"]["bytes"])
        for member in members:
            if member.name == MANIFEST:
                continue
            target: Path | None = work / DUMP
            if member.name != DUMP:
                target = files / member.name.removeprefix(MEDIA) if files else None
            expected = contents[member.name]
            if member.size != expected["bytes"] or _unpack(archive, member, target) != expected:
                what = "The dump" if member.name == DUMP else "A private file"
                raise BackupError(f"{what} does not match the checksum in its manifest.")
        # Reading to the very end makes gzip compare its own checksum and length.
        assert archive.fileobj is not None  # noqa: S101
        while archive.fileobj.read(_CHUNK):
            pass

    known = MigrationLoader(None).disk_migrations
    for app, name in manifest["migrations"].items():
        if (app, name) not in known:
            raise BackupError(
                f"The backup needs migration {app}.{name}, which Odometrix {settings.VERSION} "
                f"does not have. Restore it with version {manifest['app_version']} or newer."
            )
    _run("pg_restore", "--list", str(work / DUMP))
    return Verified(manifest, work / DUMP, files if "media" in manifest else None)


def read_manifest(source: Path) -> dict[str, Any]:
    """What an archive says about itself, without checking the rest of it."""
    with _open(source) as archive:
        first = archive.next()
        if first is None or first.name != MANIFEST:
            raise BackupError("The archive does not begin with a manifest.")
        return _read_manifest(archive, first)


@contextmanager
def _open(source: Path) -> Iterator[tarfile.TarFile]:
    try:
        with tarfile.open(source, mode="r:gz") as archive:
            yield archive
    except FileNotFoundError as error:
        raise BackupError(f"{source} does not exist.") from error
    except (tarfile.TarError, EOFError, gzip.BadGzipFile, zlib.error, ValueError) as error:
        raise BackupError("The archive is damaged or incomplete.") from error
    except OSError as error:
        raise BackupError(f"Could not unpack {source}: {error.strerror or error}.") from error


def _unpack(
    archive: tarfile.TarFile, member: tarfile.TarInfo, target: Path | None
) -> dict[str, Any]:
    """Write one file and wait for the disk, or only read it. Returns what arrived."""
    digest, size = hashlib.sha256(), 0
    if target:
        target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    reader = archive.extractfile(member)
    assert reader is not None  # noqa: S101  The member is a plain file.
    with reader, (target or Path(os.devnull)).open("wb") as stream:
        if target:
            os.fchmod(stream.fileno(), 0o600)
        while chunk := reader.read(_CHUNK):
            digest.update(chunk)
            size += len(chunk)
            stream.write(chunk)
        if target:
            stream.flush()
            os.fsync(stream.fileno())
    return {"bytes": size, "sha256": digest.hexdigest()}


def _require_space(directory: Path, needed: int) -> None:
    """Stop early. The database may live on the same disk and must not run out of room."""
    if shutil.disk_usage(directory).free < needed:
        raise BackupError(
            f"There is not enough space in {directory.parent}. This needs {needed} bytes."
        )


def target_is_empty() -> bool:
    with connection.cursor() as cursor:
        cursor.execute("SELECT NOT EXISTS (SELECT FROM pg_tables WHERE schemaname = 'public')")
        return bool(cursor.fetchone()[0])


def restore(backup: Verified) -> None:
    """Replace the database in one transaction, and first put back the files its rows name.

    On any error until the commit the old database and files stay.
    """
    if not backup.is_complete:
        _replace_database(backup)
    else:
        if backup.media is None:
            raise BackupError("The private files of this backup were not unpacked.")
        placement = media.Placement(backup.media, backup.manifest["media"]["files"])
        try:
            placement.place()
            _replace_database(backup)
        except BaseException:
            placement.undo()
            raise
    # An older backup catches up with this version.
    call_command("migrate", interactive=False, verbosity=0)
    WorkerHeartbeat.objects.all().delete()  # They describe workers from before the backup.
    for model in apps.get_models():
        model._base_manager.first()


def _replace_database(backup: Verified) -> None:
    script = backup.dump.with_suffix(".sql")
    with script.open("w") as stream:
        stream.write("DROP SCHEMA IF EXISTS public CASCADE;\nCREATE SCHEMA public;\n")
        stream.flush()
        _run("pg_restore", "--no-owner", "--no-privileges", "--file=-", str(backup.dump), to=stream)
        stream.seek(0, os.SEEK_END)
        for table, rows in backup.manifest["rows"].items():
            stream.write(
                f"DO $$ BEGIN IF (SELECT count(*) FROM public.{table}) <> {rows} THEN "  # noqa: S608
                f"RAISE EXCEPTION 'Unexpected number of rows in {table}'; END IF; END $$;\n"
            )
        if backup.is_complete:
            _check_files(stream, backup.manifest["media"])
    connection.close()
    _run("psql", "--no-psqlrc", "--quiet", "--single-transaction", "--set=ON_ERROR_STOP=1",
         f"--file={script}", to=subprocess.DEVNULL)  # fmt: skip


def _check_files(script: IO[str], listed: dict[str, Any]) -> None:
    """Refuse a database that names a file the manifest does not. Every name passed media.NAME."""
    script.write("CREATE TEMPORARY TABLE odx_files (name text PRIMARY KEY) ON COMMIT DROP;\n")
    script.write("COPY pg_temp.odx_files FROM stdin;\n")
    script.writelines(f"{name}\n" for name in (*listed["files"], *listed["missing"]))
    script.write("\\.\n")
    for place in listed["columns"]:
        table, column = place.split(".")
        script.write(
            f'DO $$ BEGIN IF EXISTS (SELECT FROM public."{table}" AS t WHERE t."{column}" <> \'\' '  # noqa: S608
            f'AND NOT EXISTS (SELECT FROM pg_temp.odx_files AS f WHERE f.name = t."{column}")) '
            f"THEN RAISE EXCEPTION 'A private file in {table} is not listed'; END IF; END $$;\n"
        )


def _dump(target: Path, scope: BackupScope) -> tuple[dict[str, Any], set[str]]:
    """Dump the database. Returns the manifest, and the private files that the dump names."""
    with transaction.atomic(), connection.cursor() as cursor:
        # pg_dump reads the same snapshot, so the row counts are exact while people keep working.
        cursor.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ")
        cursor.execute("SELECT pg_export_snapshot(), current_setting('server_version')")
        snapshot, server_version = cursor.fetchone()
        cursor.execute("SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY 1")
        tables = [name for (name,) in cursor.fetchall()]
        migrations: dict[str, str] = {}
        for app, name in sorted(MigrationRecorder(connection).applied_migrations()):
            migrations[app] = name  # Sorted, so the latest number wins.
        if not migrations:
            raise BackupError("The database has no Odometrix schema. Nothing was written.")
        rows = {}
        for table in tables:
            cursor.execute(f"SELECT count(*) FROM {connection.ops.quote_name(table)}")  # noqa: S608
            rows[table] = cursor.fetchone()[0]
        names = media.referenced() if scope is BackupScope.COMPLETE else set()
        _run("pg_dump", "--format=custom", "--no-owner", "--no-privileges",
             f"--snapshot={snapshot}", f"--file={target}")  # fmt: skip
    left_out = [] if scope is BackupScope.COMPLETE else ["media files"]
    manifest = {
        "format": FORMATS[scope.value],
        "scope": scope.value,
        "not_included": [*left_out, "deployment secrets"],
        "created_at": timezone.now().isoformat(timespec="seconds"),
        "app_version": settings.VERSION,
        "postgresql_version": server_version,
        "migrations": migrations,
        "rows": rows,
        "dump": {"file": DUMP, **media.fingerprint(target)},
    }
    return manifest, names


def _contents(manifest: dict[str, Any]) -> dict[str, dict[str, Any]]:
    """Size and checksum of everything the archive must hold beside the manifest."""
    dump = manifest["dump"]
    files = manifest.get("media", {}).get("files", {})
    return {
        DUMP: {"bytes": dump["bytes"], "sha256": dump["sha256"]},
        **{MEDIA + name: entry for name, entry in files.items()},
    }


def _read_manifest(archive: tarfile.TarFile, member: tarfile.TarInfo) -> dict[str, Any]:
    if member.size > _MAX_MANIFEST_BYTES:
        raise BackupError("The manifest is too large.")
    reader = archive.extractfile(member)
    if reader is None:
        raise BackupError("The manifest is unreadable or incomplete.")
    with reader:
        content = reader.read()
    try:
        manifest = json.loads(content)
        if FORMATS.get(manifest["scope"]) != manifest["format"]:
            raise BackupError("This version cannot restore that kind of backup.")
        valid = (
            isinstance(manifest["app_version"], str)
            and isinstance(manifest["created_at"], str)
            and manifest["migrations"]
            and all(isinstance(name, str) for name in manifest["migrations"].values())
            and manifest["rows"]
            and all(_TABLE.fullmatch(t) and type(n) is int for t, n in manifest["rows"].items())
            and manifest["dump"]["file"] == DUMP
            and _is_fingerprint({k: v for k, v in manifest["dump"].items() if k != "file"})
        )
        if manifest["scope"] == BackupScope.COMPLETE:
            valid = valid and _describes_media(manifest)
        elif "media" in manifest:
            valid = False
        if not valid:
            raise ValueError
    except (ValueError, KeyError, TypeError, AttributeError, RecursionError) as error:
        raise BackupError("The manifest is unreadable or incomplete.") from error
    return dict(manifest)


def _describes_media(manifest: dict[str, Any]) -> bool:
    listed = manifest["media"]
    names = [*listed["files"], *listed["missing"]]
    return (
        all(media.NAME.fullmatch(name) for name in names)
        and len(set(names)) == len(names)
        and all(_is_fingerprint(entry) for entry in listed["files"].values())
        and all(_COLUMN.fullmatch(place) for place in listed["columns"])
        and all(isinstance(value, str) for value in manifest["configuration"].values())
        and all(isinstance(name, str) for name in manifest["secrets_to_supply"])
    )


def _is_fingerprint(entry: dict[str, Any]) -> bool:
    return (
        entry.keys() == {"bytes", "sha256"}
        and type(entry["bytes"]) is int
        and entry["bytes"] >= 0
        and bool(_SHA256.fullmatch(entry["sha256"]))
    )


def _run(tool: str, *args: str, to: Any = subprocess.PIPE) -> None:
    """Run a PostgreSQL client tool. The password travels in the environment, not in arguments."""
    database: dict[str, Any] = connection.settings_dict
    env = {
        "PATH": os.environ.get("PATH", os.defpath),
        "LC_ALL": "C.UTF-8",
        "PGHOST": str(database["HOST"]),
        "PGPORT": str(database["PORT"]),
        "PGDATABASE": str(database["NAME"]),
        "PGUSER": str(database["USER"]),
        "PGPASSWORD": str(database["PASSWORD"]),
        "PGCONNECT_TIMEOUT": "5",
        # Give up rather than wait behind a process that is still using the tables.
        "PGOPTIONS": "-c lock_timeout=10s",
    }
    try:
        subprocess.run(  # noqa: S603
            [tool, *args], env=env, stdout=to, stderr=subprocess.PIPE, text=True, check=True
        )
    except FileNotFoundError as error:
        raise BackupError(
            f"{tool} is not installed. Odometrix needs version 17 or newer."
        ) from error
    except subprocess.CalledProcessError as error:
        reason = (error.stderr or "").strip()[-1000:]
        raise BackupError(f"{tool} failed: {reason or error.returncode}") from error
