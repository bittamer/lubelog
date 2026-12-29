from argparse import ArgumentParser
from pathlib import Path
from typing import Any

from django.core.management.base import BaseCommand, CommandError

from apps.operations import backups


class Command(BaseCommand):
    help = (
        "Write a database-only backup: accounts, sessions and records. It holds no media files and "
        "no deployment secrets. Never replaces an existing file."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        parser.add_argument("--output", type=Path, required=True, help="A new .tar.gz file.")

    def handle(self, *args: Any, **options: Any) -> None:
        output: Path = options["output"]
        try:
            manifest = backups.create(output)
        except backups.BackupError as error:
            raise CommandError(str(error)) from error
        self.stdout.write(
            self.style.SUCCESS(f"Wrote {output} ({output.stat().st_size} bytes).")
            + f"\nScope: {manifest['scope']}. Media files and deployment secrets are not included."
        )
