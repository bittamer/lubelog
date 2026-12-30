import tempfile
from argparse import ArgumentParser
from pathlib import Path
from typing import Any

from django.core.management.base import BaseCommand, CommandError
from django.db import connection

from apps.operations import backups


class Command(BaseCommand):
    help = (
        "Replace the configured database with a backup from backup_database. Checks the archive "
        "first and changes nothing if it is damaged. Stop web and worker before running this. "
        "An archive contains SQL, so restore only files you trust."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        parser.add_argument("--input", type=Path, required=True, help="A backup archive.")
        parser.add_argument(
            "--yes", action="store_true", help="Replace a database that already has tables."
        )

    def handle(self, *args: Any, **options: Any) -> None:
        source: Path = options["input"]
        target = f"“{connection.settings_dict['NAME']}” on {connection.settings_dict['HOST']}"
        try:
            with tempfile.TemporaryDirectory(prefix=".restore-", dir=source.parent) as work:
                backup = backups.verify(source, Path(work))
                manifest = backup.manifest
                self.stdout.write(
                    f"The archive is intact: {manifest['scope']}, {manifest['created_at']}, "
                    f"Odometrix {manifest['app_version']}."
                )
                if backup.is_complete:
                    raise CommandError(
                        "This backup holds private files too. Nothing was changed. Restore it "
                        "with restore_installation."
                    )
                if not options["yes"] and not backups.target_is_empty():
                    raise CommandError(
                        f"Database {target} already has tables. Nothing was changed. "
                        "Pass --yes to replace everything in it."
                    )
                backups.restore(backup)
        except backups.BackupError as error:
            raise CommandError(str(error)) from error
        except OSError as error:
            raise CommandError(f"Could not use {source}: {error.strerror}.") from error
        self.stdout.write(self.style.SUCCESS(f"Restored database {target} and read it back."))
        self.stdout.write("Media files and deployment secrets are not part of this backup.")
