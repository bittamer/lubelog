"""Manual database backups. Media files are not included until issue #47.

An archive is a gzipped tar with two files: a pg_dump of the database and a manifest that
describes and checksums it. Deployment secrets never enter either. Accounts do, with their password
hashes, so archives are created readable by their owner only.
"""

import gzip
import hashlib
import json
import os
import re
import subprocess
import tarfile
import tempfile
import zlib
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from django.apps import apps
from django.conf import settings
from django.core.management import call_command
from django.db import connection, transaction
from django.db.migrations.loader import MigrationLoader
from django.db.migrations.recorder import MigrationRecorder
from django.utils import timezone

from .configuration import BackupScope
from .models import WorkerHeartbeat

FORMAT = 1
MANIFEST = "manifest.json"
DUMP = "database.dump"
_TABLE = re.compile(r"[a-z_][a-z0-9_]*")
_CHUNK = _MAX_MANIFEST_BYTES = 1024 * 1024


class BackupError(Exception):
    """A backup or restore stopped. The message is for the operator."""


@dataclass(frozen=True)
class Verified:
    """An archive that passed every check, unpacked."""

    manifest: dict[str, Any]
    dump: Path


def create(output: Path) -> dict[str, Any]:
    """Write a new archive. It appears under its name only once it is complete."""
    if output.exists():
        raise BackupError(f"{output} already exists. Nothing was written.")
    if not output.parent.is_dir():
        raise BackupError(f"{output.parent} is not a directory. Nothing was written.")
    try:
        with tempfile.TemporaryDirectory(prefix=".backup-", dir=output.parent) as directory:
            work = Path(directory)
            manifest = _dump(work / DUMP)
            (work / MANIFEST).write_text(json.dumps(manifest, indent=2) + "\n")
            partial = work / "archive"
            # The dump is compressed already.
            with (
                os.fdopen(os.open(partial, os.O_CREAT | os.O_WRONLY, 0o600), "wb") as raw,
                gzip.GzipFile(fileobj=raw, mode="wb", compresslevel=1, filename="") as zipped,
                tarfile.open(fileobj=zipped, mode="w") as archive,
            ):
                for name in (MANIFEST, DUMP):
                    archive.add(work / name, name, filter=_anonymous)
            with partial.open("rb") as stream:
                os.fsync(stream.fileno())
            os.link(partial, output)  # Unlike a rename, this never replaces a file.
    except OSError as error:
        raise BackupError(f"Could not write {output}: {error.strerror}.") from error
    return manifest


def verify(source: Path, work: Path) -> Verified:
    """Check an archive completely without touching any database."""
    try:
        with tarfile.open(source, mode="r:gz") as archive:
            members = archive.getmembers()
            if sorted(m.name for m in members) != sorted((MANIFEST, DUMP)) or not all(
                m.isfile() for m in members
            ):
                raise BackupError("The archive does not hold exactly a manifest and a dump.")
            if archive.getmember(MANIFEST).size > _MAX_MANIFEST_BYTES:
                raise BackupError("The manifest is too large.")
            for name in (MANIFEST, DUMP):
                member = archive.extractfile(name)
                assert member is not None  # noqa: S101  isfile() above.
                with member, (work / name).open("wb") as target:
                    while chunk := member.read(_CHUNK):
                        target.write(chunk)
            # Reading to the very end makes gzip compare its own checksum and length.
            assert archive.fileobj is not None  # noqa: S101
            while archive.fileobj.read(_CHUNK):
                pass
    except FileNotFoundError as error:
        raise BackupError(f"{source} does not exist.") from error
    except (tarfile.TarError, EOFError, gzip.BadGzipFile, zlib.error, ValueError) as error:
        raise BackupError("The archive is damaged or incomplete.") from error
    except OSError as error:
        raise BackupError(f"Could not unpack {source}: {error.strerror or error}.") from error

    manifest = _read_manifest(work / MANIFEST)
    if manifest["dump"] != _describe(work / DUMP):
        raise BackupError("The dump does not match the checksum in its manifest.")
    known = MigrationLoader(None).disk_migrations
    for app, name in manifest["migrations"].items():
        if (app, name) not in known:
            raise BackupError(
                f"The backup needs migration {app}.{name}, which Odometrix {settings.VERSION} "
                f"does not have. Restore it with version {manifest['app_version']} or newer."
            )
    _run("pg_restore", "--list", str(work / DUMP))
    return Verified(manifest, work / DUMP)


def target_is_empty() -> bool:
    with connection.cursor() as cursor:
        cursor.execute("SELECT NOT EXISTS (SELECT FROM pg_tables WHERE schemaname = 'public')")
        return bool(cursor.fetchone()[0])


def restore(backup: Verified) -> None:
    """Replace the database in one transaction. On any error the old contents stay."""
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
    connection.close()
    _run("psql", "--no-psqlrc", "--quiet", "--single-transaction", "--set=ON_ERROR_STOP=1",
         f"--file={script}", to=subprocess.DEVNULL)  # fmt: skip
    # An older backup catches up with this version.
    call_command("migrate", interactive=False, verbosity=0)
    WorkerHeartbeat.objects.all().delete()  # They describe workers from before the backup.
    for model in apps.get_models():
        model._base_manager.first()


def _dump(target: Path) -> dict[str, Any]:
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
        _run("pg_dump", "--format=custom", "--no-owner", "--no-privileges",
             f"--snapshot={snapshot}", f"--file={target}")  # fmt: skip
    return {
        "format": FORMAT,
        "scope": BackupScope.DATABASE_ONLY.value,
        "not_included": ["media files", "deployment secrets"],
        "created_at": timezone.now().isoformat(timespec="seconds"),
        "app_version": settings.VERSION,
        "postgresql_version": server_version,
        "migrations": migrations,
        "rows": rows,
        "dump": _describe(target),
    }


def _read_manifest(path: Path) -> dict[str, Any]:
    try:
        manifest = json.loads(path.read_text())
        if manifest["format"] != FORMAT or manifest["scope"] != BackupScope.DATABASE_ONLY:
            raise BackupError("This version cannot restore that kind of backup.")
        valid = (
            isinstance(manifest["app_version"], str)
            and isinstance(manifest["created_at"], str)
            and manifest["migrations"]
            and all(isinstance(name, str) for name in manifest["migrations"].values())
            and manifest["rows"]
            and all(_TABLE.fullmatch(t) and type(n) is int for t, n in manifest["rows"].items())
        )
        if not valid or "dump" not in manifest:
            raise ValueError
    except (ValueError, KeyError, TypeError, AttributeError) as error:
        raise BackupError("The manifest is unreadable or incomplete.") from error
    return dict(manifest)


def _describe(path: Path) -> dict[str, Any]:
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"file": DUMP, "bytes": path.stat().st_size, "sha256": digest}


def _anonymous(member: tarfile.TarInfo) -> tarfile.TarInfo:
    """Leave out the names and numbers of the operating system account."""
    member.uid = member.gid = 0
    member.uname = member.gname = ""
    member.mode = 0o600
    return member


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
