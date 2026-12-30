import json
import os
from argparse import ArgumentParser, ArgumentTypeError
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from django.core.management.base import BaseCommand, CommandError

from apps.legacy import report
from apps.legacy.media import Media
from apps.legacy.preview import ChoiceError, Choices, build
from apps.legacy.sources import SourceError, read_litedb, read_postgres
from apps.operations import installation

ADDRESS = "ODX_LEGACY_DATABASE"


def _pair(value: str) -> tuple[str, str]:
    # Legacy names can hold an equals sign. Odometrix usernames cannot.
    legacy, _, account = value.rpartition("=")
    if not legacy or not account:
        raise ArgumentTypeError(f"“{value}” does not look like NAME=ACCOUNT.")
    return legacy, account


def _vehicle(value: str) -> tuple[int, str]:
    number, account = _pair(value)
    if not number.isdecimal():
        raise ArgumentTypeError(f"“{number}” is not the number of a vehicle.")
    return int(number), account


class Command(BaseCommand):
    help = (
        "Show what an import from LubeLogger would do: whose garage each vehicle goes to, how many "
        "records of each kind, which fields have no counterpart and which files are missing. "
        "Imports nothing and changes neither installation. Fails while an owner is undecided."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        database = parser.add_mutually_exclusive_group(required=True)
        database.add_argument("--litedb", type=Path, metavar="FILE", help="Its cartracker.db.")
        database.add_argument(
            "--postgres",
            action="store_true",
            help=f"Read PostgreSQL at the address in {ADDRESS}, which can hold a password.",
        )
        parser.add_argument(
            "--media",
            type=Path,
            required=True,
            metavar="DIRECTORY",
            help="Its data directory, with images/ and documents/.",
        )
        parser.add_argument(
            "--user",
            type=_pair,
            nargs="+",
            action="extend",
            default=[],
            metavar="NAME=ACCOUNT",
            help="Who a legacy user is here. Vehicles that only they can open go to that account.",
        )
        parser.add_argument(
            "--vehicle",
            type=_vehicle,
            nargs="+",
            action="extend",
            default=[],
            metavar="NUMBER=ACCOUNT",
            help="Who gets a vehicle that several people or nobody can open.",
        )
        parser.add_argument(
            "--time-zone",
            metavar="ZONE",
            help="The old server's, such as Asia/Jakarta. Only for LiteDB. UTC unless given.",
        )
        parser.add_argument("--json", action="store_true", help="Print everything as JSON.")

    def handle(self, *args: Any, **options: Any) -> None:
        if options["postgres"] and options["time_zone"]:
            raise CommandError("--time-zone is only for LiteDB. PostgreSQL holds plain days.")
        choices = Choices(
            people=_once(options["user"], "user"), vehicles=_once(options["vehicle"], "vehicle")
        )
        try:
            zone = ZoneInfo(options["time_zone"] or "UTC")
        except (ZoneInfoNotFoundError, ValueError, OSError) as error:
            raise CommandError(f"No time zone is named “{options['time_zone']}”.") from error
        if not options["media"].is_dir():
            raise CommandError(f"{options['media']} is not a directory.")
        try:
            if options["postgres"]:
                source = read_postgres(os.environ.get(ADDRESS, ""))
            else:
                source = read_litedb(options["litedb"], zone)
            media = Media(options["media"], installation.max_upload_bytes())
            preview = build(source, media, choices)
        except (SourceError, ChoiceError) as error:
            raise CommandError(str(error)) from error
        if options["json"]:
            text = json.dumps(report.as_json(preview), indent=2, ensure_ascii=False)
            self.stdout.write(text)
        else:
            self.stdout.write(report.as_text(preview))
        if not preview.ready:
            count = len(preview.problems)
            raise CommandError(
                f"{count} {'vehicle has' if count == 1 else 'vehicles have'} no owner yet. "
                "Nothing was changed."
            )
        if not options["json"]:
            self.stdout.write(self.style.SUCCESS("Every vehicle has an owner."))


def _once(pairs: "list[tuple[Any, str]]", kind: str) -> dict[Any, str]:
    found = dict(pairs)
    if len(found) != len(pairs):
        raise CommandError(f"Name each {kind} only once.")
    return found
