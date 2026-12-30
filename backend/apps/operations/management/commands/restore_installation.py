import json
import tempfile
from argparse import ArgumentParser
from pathlib import Path
from typing import Any

from django.core.management.base import BaseCommand, CommandError
from django.db import connection

from apps.operations import backups, configuration, media


class Command(BaseCommand):
    help = (
        "Replace the configured database and put back the private files from a backup. Takes "
        "complete backups and those of the database alone. Checks the archive first and changes "
        "nothing if it is damaged. Stop web and worker before running this. An archive contains "
        "SQL, so restore only files you trust."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        parser.add_argument("--input", type=Path, required=True, help="A backup archive.")
        parser.add_argument(
            "--yes",
            action="store_true",
            help="Go ahead although the database has tables or the media directory has files.",
        )

    def handle(self, *args: Any, **options: Any) -> None:
        source: Path = options["input"]
        target = f"“{connection.settings_dict['NAME']}” on {connection.settings_dict['HOST']}"
        try:
            with (
                tempfile.TemporaryDirectory(prefix=".restore-", dir=source.parent) as work,
                media.staging() as staged,
            ):
                backup = backups.verify(source, Path(work), staged)
                manifest = backup.manifest
                self.stdout.write(
                    f"The archive is intact: {manifest['scope']}, {manifest['created_at']}, "
                    f"Odometrix {manifest['app_version']}."
                )
                if not options["yes"]:
                    self._require_empty(target, backup.is_complete)
                backups.restore(backup)
        except backups.BackupError as error:
            raise CommandError(str(error)) from error
        except OSError as error:
            raise CommandError(f"Could not use {source}: {error.strerror}.") from error
        self.stdout.write(self.style.SUCCESS(f"Restored database {target} and read it back."))
        if backup.is_complete:
            self._report_files(manifest)
            self._compare_settings(manifest["configuration"])
        else:
            self.stdout.write("Private files are not part of this backup.")
        self.stdout.write("Deployment secrets are not part of any backup.")

    def _require_empty(self, target: str, with_files: bool) -> None:
        if not backups.target_is_empty():
            found = f"Database {target} already has tables"
        elif with_files and media.stored():
            found = f"The media directory {media.root()} already has files"
        else:
            return
        raise CommandError(
            f"{found}. Nothing was changed. Pass --yes to replace everything in the database. "
            "Files that the backup does not mention stay."
        )

    def _report_files(self, manifest: dict[str, Any]) -> None:
        listed = manifest["media"]
        self.stdout.write(f"Private files in place: {len(listed['files'])}.")
        if listed["missing"]:
            self.stderr.write(
                self.style.WARNING(
                    f"Private files lost before the backup was made: {len(listed['missing'])}."
                )
            )
        if unknown := len(media.stored() - media.referenced()):
            self.stdout.write(
                f"Files in {media.root()} that this backup does not mention: {unknown}. They stay."
            )

    def _compare_settings(self, then: dict[str, str]) -> None:
        """People may be unable to sign in under another mode or provider than before."""
        now = configuration.public()
        for name in sorted(now.keys() & then.keys()):
            if now[name] != then[name]:
                was, value = (json.dumps(v, ensure_ascii=False) for v in (then[name], now[name]))
                self.stdout.write(f"{name} is {value} here and was {was} in the backup.")
