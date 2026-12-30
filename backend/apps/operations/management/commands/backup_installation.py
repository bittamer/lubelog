from argparse import ArgumentParser
from pathlib import Path
from typing import Any

from django.core.management.base import BaseCommand, CommandError

from apps.operations import backups


class Command(BaseCommand):
    help = (
        "Write a complete backup: the database, every private photo and attachment, and the "
        "deployment settings that are not secret. Reads it back before it gets its name. Never "
        "replaces an existing file. People can keep working meanwhile."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        parser.add_argument("--output", type=Path, required=True, help="A new .tar.gz file.")

    def handle(self, *args: Any, **options: Any) -> None:
        output: Path = options["output"]
        try:
            manifest = backups.create_complete(output)
        except backups.BackupError as error:
            raise CommandError(str(error)) from error
        media = manifest["media"]
        self.stdout.write(
            self.style.SUCCESS(f"Wrote {output} ({output.stat().st_size} bytes) and read it back.")
            + f"\nScope: {manifest['scope']}, with {len(media['files'])} private files. "
            "Deployment secrets are not included."
        )
        if media["missing"]:
            self.stderr.write(
                self.style.WARNING(
                    f"Private files lost before this backup: {len(media['missing'])}. The "
                    "manifest names them. An older backup may still have them."
                )
            )
