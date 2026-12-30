"""What the commands that read a legacy installation have in common: its address and the choices."""

import os
from argparse import ArgumentParser, ArgumentTypeError
from datetime import date
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from django.core.exceptions import ValidationError
from django.core.management.base import BaseCommand, CommandError

from apps.garages.currencies import validate_currency
from apps.operations import installation
from apps.records.models import ReadingUnit
from apps.vehicles.models import VehicleClass

from .details import day_of
from .media import Media
from .models import INSTALLATION_LIMIT
from .preview import INSTALLATION, ChoiceError, Choices, Preview
from .sources import Source, SourceError, read_litedb, read_postgres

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


def _class(value: str) -> tuple[int, VehicleClass]:
    number, kind = _vehicle(value)
    if kind not in VehicleClass.values:
        raise ArgumentTypeError(f"“{kind}” is neither {' nor '.join(VehicleClass.values)}.")
    return number, VehicleClass(kind)


def _date(value: str) -> tuple[int, date | None]:
    number, text = _vehicle(value)
    day = day_of(text)
    if day is None and text != "unknown":
        raise ArgumentTypeError(f"“{text}” is neither a date such as 2022-08-17 nor unknown.")
    return number, day


def _currency(value: str) -> str:
    code = value.strip().upper()
    try:
        validate_currency(code)
    except ValidationError as error:
        raise ArgumentTypeError(error.messages[0]) from error
    return code


def _installation(value: str) -> str:
    name = value.strip().casefold()
    if not name or not name.isprintable() or len(name) > INSTALLATION_LIMIT:
        raise ArgumentTypeError(f"Use a name of 1 to {INSTALLATION_LIMIT} characters.")
    return name


class LegacyCommand(BaseCommand):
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
            "--class",
            dest="classes",
            type=_class,
            nargs="+",
            action="extend",
            default=[],
            metavar="NUMBER=CLASS",
            help=f"What each vehicle is: {' or '.join(VehicleClass.values)}.",
        )
        for option, event in (("--purchased", "purchase"), ("--sold", "sale")):
            parser.add_argument(
                option,
                type=_date,
                nargs="+",
                action="extend",
                default=[],
                metavar="NUMBER=DATE",
                help=f"The day of a {event} whose date is unclear or wrong, as YYYY-MM-DD, "
                "or unknown.",
            )
        parser.add_argument(
            "--meter-replaced",
            type=_date,
            nargs="+",
            action="extend",
            default=[],
            metavar="NUMBER=DATE",
            help="The first day with a new odometer, as YYYY-MM-DD. Readings since then become "
            "what it showed. With unknown they stay as LubeLogger stored them.",
        )
        parser.add_argument(
            "--distance-unit",
            choices=ReadingUnit.values,
            help="What the readings are in. Nothing is converted.",
        )
        parser.add_argument(
            "--fuel-unit",
            choices=("litre", "gallon"),
            help="What fuel is measured in. A gallon is a US gallon. Nothing is converted.",
        )
        parser.add_argument(
            "--currency",
            type=_currency,
            metavar="CODE",
            help="What prices and costs are in, such as IDR. The garages have to use it too.",
        )
        parser.add_argument(
            "--installation",
            type=_installation,
            default=INSTALLATION,
            metavar="NAME",
            help="Tells several legacy installations apart. Keep the name when you repeat an "
            f"import. {INSTALLATION} unless given.",
        )
        parser.add_argument(
            "--time-zone",
            metavar="ZONE",
            help="The old server's, such as Asia/Jakarta. Its days begin there. UTC unless given.",
        )
        parser.add_argument("--json", action="store_true", help="Print everything as JSON.")

    def work(self, source: Source, media: Media, choices: Choices, options: Any) -> None:
        raise NotImplementedError

    def refuse(self, preview: Preview) -> CommandError:
        count = len(preview.problems)
        return CommandError(
            f"{count} {'decision is' if count == 1 else 'decisions are'} left. Nothing was changed."
        )

    def handle(self, *args: Any, **options: Any) -> None:
        try:
            zone = ZoneInfo(options["time_zone"] or "UTC")
        except (ZoneInfoNotFoundError, ValueError, OSError) as error:
            raise CommandError(f"No time zone is named “{options['time_zone']}”.") from error
        choices = Choices(
            people=_once(options["user"], "user"),
            vehicles=_once(options["vehicle"], "vehicle"),
            classes=_once(options["classes"], "vehicle", " with --class"),
            purchased=_once(options["purchased"], "vehicle", " with --purchased"),
            sold=_once(options["sold"], "vehicle", " with --sold"),
            currency=options["currency"],
            installation=options["installation"],
            replaced=_once(options["meter_replaced"], "vehicle", " with --meter-replaced"),
            distance_unit=options["distance_unit"],
            fuel_unit=options["fuel_unit"],
            zone=zone,
        )
        if not options["media"].is_dir():
            raise CommandError(f"{options['media']} is not a directory.")
        try:
            if options["postgres"]:
                source = read_postgres(os.environ.get(ADDRESS, ""))
            else:
                source = read_litedb(options["litedb"], zone)
            media = Media(options["media"], installation.max_upload_bytes())
            self.work(source, media, choices, options)
        except (SourceError, ChoiceError) as error:
            raise CommandError(str(error)) from error


def _once(pairs: "list[tuple[Any, Any]]", kind: str, where: str = "") -> dict[Any, Any]:
    found = dict(pairs)
    if len(found) != len(pairs):
        raise CommandError(f"Name each {kind} only once{where}.")
    return found
