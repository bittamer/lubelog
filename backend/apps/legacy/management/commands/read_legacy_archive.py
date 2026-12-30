import json
from argparse import ArgumentParser
from decimal import Decimal
from pathlib import Path
from typing import Any

from django.core.management.base import BaseCommand, CommandError

from apps.legacy import archive
from apps.legacy.report import TABLES, printable
from apps.legacy.sources import READ


class Command(BaseCommand):
    help = (
        "Check every byte of a legacy archive, and show or unpack what it holds. Needs neither "
        "LubeLogger nor a database."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        parser.add_argument("--input", type=Path, required=True, metavar="FILE")
        parser.add_argument(
            "--show",
            choices=sorted(READ),
            metavar="TABLE",
            help=f"Print its records as JSON with their files. One of {', '.join(READ)}.",
        )
        parser.add_argument(
            "--vehicle", type=int, metavar="NUMBER", help="Only those of one LubeLogger vehicle."
        )
        parser.add_argument(
            "--extract",
            type=Path,
            metavar="DIRECTORY",
            help="Unpack everything into a new or empty directory.",
        )

    def handle(self, *args: Any, **options: Any) -> None:
        source: Path = options["input"]
        if options["vehicle"] is not None and not options["show"]:
            raise CommandError("--vehicle needs --show.")
        try:
            contents = archive.read(source)
            if options["extract"]:  # Not before all of it proved intact.
                archive.read(source, options["extract"])
        except archive.ArchiveError as error:
            raise CommandError(str(error)) from error
        manifest = contents.manifest
        if table := options["show"]:
            self.stdout.write(self._records(contents, table, options["vehicle"]))
            return
        self.stdout.write(self.style.SUCCESS("The archive is intact."))
        made = f"{manifest['created_at']} by Odometrix {manifest['app_version']}"
        self.stdout.write(printable(f"Made: {made}, from “{manifest['installation']}”"))
        for name, documents in contents.records.items():
            if documents:
                self.stdout.write(f"  {TABLES[name]:<26}{len(documents):>7}")
        files = [name for name in manifest["contents"] if name.startswith(archive.FILES)]
        self.stdout.write(f"  {'Files':<26}{len(files):>7}")
        self.stdout.write("It does not hold:")
        for omission in manifest["left_out"]:
            where = f"{omission['table']}: " if omission["table"] else ""
            place = f" {omission['location']}" if omission["location"] else ""
            self.stdout.write(printable(f"  {where}{omission['message']}{place}"))
        if options["extract"]:
            self.stdout.write(f"Unpacked into {options['extract']}. Treat it as private.")

    def _records(self, contents: archive.Contents, table: str, vehicle: int | None) -> str:
        files: dict[int, list[Any]] = {}
        for attachment in contents.manifest["attachments"]:
            if attachment["table"] == table:
                kept = {name: attachment[name] for name in ("name", "location", "file", "state")}
                files.setdefault(attachment["record"], []).append(kept)
        owner = "Id" if table == "vehicles" else "VehicleId"
        found = [
            {"record": document, "files": files.get(document["Id"], [])}
            for document in contents.records[table]
            if vehicle is None or document.get(owner) == vehicle
        ]
        # A decimal that is not text already is one that a float holds exactly.
        return json.dumps(found, indent=2, ensure_ascii=False, default=_number)


def _number(value: Any) -> float:
    assert isinstance(value, Decimal)  # noqa: S101 - JSON has nothing else that is unknown.
    return float(value)
