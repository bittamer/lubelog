import os
import shutil
from argparse import ArgumentParser
from pathlib import Path
from typing import Any

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.db import Error, connection, transaction
from django.db.migrations.exceptions import InconsistentMigrationHistory
from django.db.migrations.executor import MigrationExecutor

from apps.operations import media, remote, replication
from apps.operations.models import BackupCopy
from apps.operations.replication import ReplicationStatus

GIB = 1024**3


class Command(BaseCommand):
    help = (
        "Say whether this version can take over the installation: that it knows the schema, that "
        "backups are copied elsewhere and that there is room for a recovery point and for going "
        "back. Changes nothing. tools/upgrade.py runs it from the new image while the previous "
        "version keeps working."
    )

    # This code is newer than the database. Ask only for columns by name, never for whole rows,
    # because a model may already have columns that the pending migrations add.

    def add_arguments(self, parser: ArgumentParser) -> None:
        parser.add_argument(
            "--keep-free", type=float, default=1, metavar="GIB", help="Room that has to stay free."
        )

    def handle(self, *args: Any, **options: Any) -> None:
        self.failed = False
        try:
            with transaction.atomic(), connection.cursor() as cursor:
                cursor.execute("SET TRANSACTION READ ONLY")
                self._schema()
                cursor.execute("SELECT pg_database_size(current_database())")
                database = cursor.fetchone()[0]
                self._copies()
                known = dict(
                    BackupCopy.objects.exclude(copied_at=None)
                    .order_by("-copied_at")
                    .values_list("name", "sha256")
                )
        except Error as error:
            raise CommandError(f"The database does not answer: {type(error).__name__}.") from error
        self._destination(known)
        self._space(database, int(options["keep_free"] * GIB))
        if self.failed:
            raise CommandError("This version cannot take over yet. Nothing was changed.")

    def _check(self, passed: bool, claim: str, hint: str) -> None:
        self.stdout.write(f"ok    {claim}" if passed else f"FAIL  {claim}. {hint}")
        self.failed |= not passed

    def _schema(self) -> None:
        executor = MigrationExecutor(connection)
        loader = executor.loader
        unknown = sorted(set(loader.applied_migrations) - set(loader.disk_migrations))
        self._check(
            bool(loader.applied_migrations) and not unknown,
            f"Odometrix {settings.VERSION} in this image knows the database",
            "The database is newer. Going back needs the matching backup, not this image. "
            f"Unknown here: {', '.join('.'.join(one) for one in unknown[:3])}"
            if unknown
            else "The database has no Odometrix schema",
        )
        try:
            loader.check_consistent_history(connection)
        except InconsistentMigrationHistory as error:
            self._check(False, "The migrations were applied in order", str(error))
        plan = executor.migration_plan(loader.graph.leaf_nodes())
        self.stdout.write(f"      Migrations to run: {len(plan)}")
        for migration, _ in plan:
            self.stdout.write(f"        {migration.app_label}.{migration.name}")

    def _copies(self) -> None:
        found = replication.status()
        hint = {
            ReplicationStatus.OFF: "Set it up first, as docs/local-setup.md explains",
            ReplicationStatus.WAITING: "Wait until the first or next copy is complete",
            ReplicationStatus.FAILING: "The log of the worker says why",
        }.get(found["status"], "")
        self._check(
            found["status"] == ReplicationStatus.OK,
            "Every backup was copied off this server and read back",
            hint,
        )

    def _destination(self, known: dict[str, str]) -> None:
        """A populated bucket might belong to a different installation."""
        matched = False
        problem = "No verified copy from this installation was found"
        try:
            destination = remote.Destination()
            names = {archive.name for archive in destination.archives()}
            for name, digest in known.items():
                if name in names and digest:
                    found = destination.find(name)
                    matched = bool(found and found.sha256 == digest)
                    if not matched:
                        problem = "The latest available copy has a different checksum"
                    break
        except remote.RemoteError as error:
            problem = str(error)
        self._check(
            matched, "The destination answers and has backups from this installation", problem
        )

    def _space(self, database: int, keep_free: int) -> None:
        """An upgrade keeps one archive. Going back fetches another, unpacks it and holds the
        old and the new database at once. An archive is smaller than what is in it."""
        files = sum(size(media.root() / name) for name in media.stored())
        needed = 3 * files + 6 * database + keep_free
        for folder in (Path(settings.BACKUP_ROOT), media.root()):
            free = shutil.disk_usage(folder).free if folder.is_dir() else 0
            self._check(
                free >= needed and os.access(folder, os.W_OK),
                f"{folder} has room for a recovery point and for going back",
                f"It needs {needed / GIB:.1f} GiB and has {free / GIB:.1f}",
            )


def size(path: Path) -> int:
    try:
        return path.stat().st_size
    except FileNotFoundError:  # Somebody removed it just now.
        return 0
