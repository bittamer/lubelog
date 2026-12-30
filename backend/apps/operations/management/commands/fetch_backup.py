from argparse import ArgumentParser
from pathlib import Path
from typing import Any

from django.core.management.base import BaseCommand, CommandError

from apps.operations import backups, remote, replication


class Command(BaseCommand):
    help = (
        "List the backups at the S3-compatible destination, or download one and check every byte. "
        "Restore it with restore_installation afterwards. Needs no database, changes nothing at "
        "the destination and never replaces an existing file."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        which = parser.add_mutually_exclusive_group(required=True)
        which.add_argument("--list", action="store_true", help="Show what is there.")
        which.add_argument("--latest", action="store_true", help="The newest scheduled backup.")
        which.add_argument("--name", help="A name from --list.")
        parser.add_argument("--output", type=Path, help="A new .tar.gz file.")

    def handle(self, *args: Any, **options: Any) -> None:
        output: Path | None = options["output"]
        if not options["list"] and output is None:
            raise CommandError("Say where to write the backup with --output.")
        try:
            destination = remote.Destination()
            if output is None or options["list"]:
                self._show(destination.archives())
                return
            name = options["name"] or replication.latest(destination)
            manifest = replication.fetch(destination, name, output)
        except (backups.BackupError, remote.RemoteError) as error:
            raise CommandError(str(error)) from error
        self.stdout.write(
            self.style.SUCCESS(f"Fetched {name} to {output} and checked every byte.")
            + f"\nScope: {manifest['scope']}. Made: {manifest['created_at']} by Odometrix "
            f"{manifest['app_version']}."
        )

    def _show(self, archives: list[remote.Found]) -> None:
        for found in archives:
            self.stdout.write(f"{found.name}  {found.bytes} bytes")
        self.stdout.write(f"Backups at the destination: {len(archives)}.")
