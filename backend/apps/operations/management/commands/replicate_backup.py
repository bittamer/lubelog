from argparse import ArgumentParser
from pathlib import Path
from typing import Any

from django.core.management.base import BaseCommand, CommandError

from apps.operations import backups, remote, replication


class Command(BaseCommand):
    help = (
        "Copy one complete backup from the backups directory to the S3-compatible destination and "
        "read it back. Goes on where an earlier attempt stopped. Never replaces another archive. "
        "The worker does this by itself for scheduled backups."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        parser.add_argument("--input", type=Path, required=True, help="A backup archive.")

    def handle(self, *args: Any, **options: Any) -> None:
        try:
            copy = replication.send(options["input"])
        except backups.BackupError as error:
            raise CommandError(str(error)) from error
        except remote.RemoteError as error:
            raise CommandError(
                f"The backup is not copied yet: {error}. Run this again to go on. If the worker "
                "copies backups, it also goes on by itself."
            ) from error
        self.stdout.write(
            self.style.SUCCESS(f"Copied {copy.name} ({copy.bytes} bytes) and read it back.")
        )
