"""The synthetic LubeLogger installations as an operator reaches them, and the usual choices."""

import hashlib
import json
from collections.abc import Callable
from datetime import UTC, date
from pathlib import Path
from typing import TYPE_CHECKING, Any

import psycopg
from django.db import connection
from psycopg import sql

from apps.accounts.models import User
from apps.legacy.importing import Import as Imported
from apps.legacy.sources import Source, read_litedb
from apps.vehicles.models import Vehicle, VehicleClass

if TYPE_CHECKING:
    from .conftest import Browser

Import = Callable[..., Any]  # The command, by kind of database.
Bring = Callable[..., Imported]  # The same without the command, for a source changed in memory.

LEGACY = Path(__file__).resolve().parents[2] / "fixtures" / "legacy"
KINDS = ("litedb", "postgresql")
READER = "legacy_reader"
OWNERS = ("--user", "sari=sari", "budi=budi", "--vehicle", "1=sari")
CLASSES = ("--class", "1=car", "2=motorcycle", "3=motorcycle", "4=car", "5=car")
UNITS = ("--distance-unit", "km", "--fuel-unit", "litre", "--meter-replaced", "2=2024-05-18")
DETAILS = (*CLASSES, *UNITS, "--purchased", "3=2022-08-17", "--currency", "IDR")
MAPPED = (*OWNERS, *DETAILS)
MAPPED_SPARSE = ("--user", "rina=sari", "--class", "1=motorcycle")


def data(source: str) -> Path:
    return LEGACY / source / "data"


def facts(source: str) -> Any:
    return json.loads((LEGACY / source / "facts.json").read_text())


def address(database: str, user: str | None = None) -> str:
    own = connection.settings_dict
    return psycopg.conninfo.make_conninfo(
        host=own["HOST"], port=own["PORT"], dbname=database,
        user=user or own["USER"], password=own["PASSWORD"],
    )  # fmt: skip


def lubelogger(source: str) -> Any:
    """What the frozen application itself calculates for each vehicle."""
    return json.loads((LEGACY / source / "lubelogger.json").read_text())["vehicles"]


def files_of(root: Path) -> dict[str, Any]:
    return {
        str(path.relative_to(root)): (
            path.stat().st_mtime_ns,
            path.stat().st_mode,
            hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else "",
        )
        for path in [root, *root.rglob("*")]
    }


def rows_of(database: str) -> dict[str, Any]:
    """Every row of every table with the transaction that wrote it, and every sequence."""
    with psycopg.connect(address(database)) as own:
        tables = own.execute(
            "SELECT schemaname, tablename FROM pg_tables "
            "WHERE schemaname NOT IN ('pg_catalog', 'information_schema') ORDER BY 1, 2"
        ).fetchall()
        found: dict[str, Any] = {
            f"{schema}.{table}": own.execute(
                sql.SQL("SELECT xmin::text, ctid::text, t::text FROM {} t ORDER BY ctid").format(
                    sql.Identifier(schema, table)
                )
            ).fetchall()
            for schema, table in tables
        }
        found["sequences"] = own.execute("SELECT * FROM pg_sequences ORDER BY 1, 2").fetchall()
    return found


def arguments(kind: str, source: str) -> list[str]:
    """The options that name a source. For PostgreSQL its address has to be in the environment."""
    database = ["--postgres"]
    if kind == "litedb":
        database = ["--litedb", str(data(source) / "cartracker.db")]
    return [*database, "--media", str(data(source))]


CHOICES: dict[str, Any] = {
    "people": {"sari": "sari", "budi": "budi"},
    "vehicles": {1: "sari"},
    "classes": dict.fromkeys(range(1, 6), VehicleClass.CAR),
    "purchased": {3: date(2022, 8, 17)},
    "currency": "IDR",
    "distance_unit": "km",
    "fuel_unit": "litre",
    "replaced": {2: date(2024, 5, 18)},
}


def litedb(source: str = "primary") -> Source:
    return read_litedb(data(source) / "cartracker.db", UTC)


def legacy(number: int, installation: str = "lubelogger") -> Vehicle:
    return Vehicle.objects.get(
        legacy_origin__legacy_id=number, legacy_origin__installation=installation
    )


def sign_in(browser: "Browser", name: str) -> "Browser":
    from .conftest import PASSWORD

    user = User.objects.get(username=name)
    user.set_password(PASSWORD)
    user.save()
    assert browser.login(name).status_code == 200
    return browser
