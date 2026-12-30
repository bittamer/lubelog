import json
import tempfile
from argparse import ArgumentParser
from pathlib import Path
from typing import Any

from django.core.management.base import BaseCommand, CommandError

from apps.operations import backups


class Command(BaseCommand):
    help = (
        "Check every byte of a backup and show what it holds. Changes neither the database nor "
        "the media directory, and needs no running database."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        parser.add_argument("--input", type=Path, required=True, help="A backup archive.")

    def handle(self, *args: Any, **options: Any) -> None:
        source: Path = options["input"]
        try:
            with tempfile.TemporaryDirectory(prefix=".verify-", dir=source.parent) as work:
                manifest = backups.verify(source, Path(work)).manifest
        except backups.BackupError as error:
            raise CommandError(str(error)) from error
        except OSError as error:
            raise CommandError(f"Could not use {source}: {error.strerror}.") from error
        self.stdout.write(
            self.style.SUCCESS("The archive is intact.")
            + f"\nScope: {manifest['scope']}"
            + f"\nMade: {manifest['created_at']} by Odometrix {manifest['app_version']}, "
            f"PostgreSQL {manifest['postgresql_version']}"
            + f"\nDatabase: {sum(manifest['rows'].values())} rows"
        )
        if "media" not in manifest:
            self.stdout.write("Private files and deployment settings are not part of it.")
            return
        media = manifest["media"]
        size = sum(file["bytes"] for file in media["files"].values())
        self.stdout.write(f"Private files: {len(media['files'])}, {size} bytes")
        if media["missing"]:
            self.stdout.write(f"Private files lost before it was made: {len(media['missing'])}")
        self.stdout.write("Deployment settings at the time:")
        for name, value in manifest["configuration"].items():
            self.stdout.write(f"  {name}={json.dumps(value, ensure_ascii=False)}")
        needed = ", ".join(manifest["secrets_to_supply"])
        self.stdout.write(f"Secrets it does not hold: {needed}")
