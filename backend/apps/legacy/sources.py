"""Take everything but the secrets out of a LubeLogger installation, the same from either database.

Passwords, tokens, API keys, email addresses and preferences are never asked for. The tables that
hold only those are counted, and of an account only its name is read and whether it administers.
"""

import json
from collections.abc import Mapping
from dataclasses import dataclass, field
from datetime import date, datetime, time, tzinfo
from decimal import Decimal
from functools import partial
from pathlib import Path
from typing import Any

import psycopg
from psycopg import IsolationLevel, sql
from psycopg.conninfo import conninfo_to_dict
from psycopg.types.json import set_json_loads

from .litedb import LiteDb, LiteDbError

Document = dict[str, Any]

# Tables whose documents belong to a vehicle.
BY_VEHICLE = (
    "gasrecords", "servicerecords", "collisionrecords", "upgraderecords", "taxrecords",
    "odometerrecords", "notes", "reminderrecords", "planrecords", "supplyrecords",
    "equipmentrecords", "inspectionrecords", "planrecordtemplates", "inspectionrecordtemplates",
)  # fmt: skip
CUSTOM_FIELDS = "extrafields"  # How its owners defined their own fields, by kind of record.
READ = ("vehicles", *BY_VEHICLE, CUSTOM_FIELDS)
# Tables that are only counted. They hold secrets and settings.
COUNTED = ("userconfigrecords", "tokenrecords", "apikeyrecords")
KNOWN = {*READ, *COUNTED, "userrecords", "useraccessrecords", "userhouseholdrecords"}

_DATES = ("Date", "DateCreated", "DateModified")
# Forms that somebody saved to fill in again. Their days are text in the old server's format.
_TEMPLATES = ("planrecordtemplates", "inspectionrecordtemplates")
_MONTHS = {
    "Other": 0, "OneMonth": 1, "ThreeMonths": 3, "SixMonths": 6, "OneYear": 12, "TwoYears": 24,
    "ThreeYears": 36, "FiveYears": 60,
}  # fmt: skip
_PRIORITIES = {"Critical": 0, "Normal": 1, "Low": 2}
_KINDS = {
    "ServiceRecord": 0, "RepairRecord": 1, "GasRecord": 2, "TaxRecord": 3, "UpgradeRecord": 4,
    "ReminderRecord": 5, "NoteRecord": 6, "SupplyRecord": 7, "Dashboard": 8, "PlanRecord": 9,
    "OdometerRecord": 10, "VehicleRecord": 11, "InspectionRecord": 12, "EquipmentRecord": 13,
}  # fmt: skip
# LiteDB stores these by name and PostgreSQL by number, wherever they are in a document.
ENUMS = {
    "Priority": _PRIORITIES,
    "Progress": {"Backlog": 0, "InProgress": 1, "Testing": 2, "Done": 3},
    "ImportMode": _KINDS,
    "ActionItemType": _KINDS,
    "ActionItemPriority": _PRIORITIES,
    # Of a custom field, and of a question in an inspection. No name means both.
    "FieldType": {
        "Text": 0, "Number": 1, "Decimal": 2, "Date": 3, "Time": 4, "Location": 5,
        "Check": 1, "Radio": 2,
    },
    "DashboardMetrics": {"Default": 0, "TotalCost": 1, "CostPerMile": 2},
    "Metric": {"Date": 0, "Odometer": 1, "Both": 2},
    "ReminderMonthInterval": _MONTHS,
    "RecurringInterval": _MONTHS,
    "CustomMonthIntervalUnit": {"Months": 1, "Days": 2},
    "ReminderMileageInterval": {
        "Other": 0, "FiftyMiles": 50, "OneHundredMiles": 100, "FiveHundredMiles": 500,
        "OneThousandMiles": 1000, "ThreeThousandMiles": 3000, "FourThousandMiles": 4000,
        "FiveThousandMiles": 5000, "SevenThousandFiveHundredMiles": 7500,
        "TenThousandMiles": 10000, "FifteenThousandMiles": 15000, "TwentyThousandMiles": 20000,
        "ThirtyThousandMiles": 30000, "FortyThousandMiles": 40000, "FiftyThousandMiles": 50000,
        "SixtyThousandMiles": 60000, "OneHundredThousandMiles": 100000,
        "OneHundredFiftyThousandMiles": 150000,
    },
}  # fmt: skip


class SourceError(Exception):
    """The source cannot be read. The message is for the operator and holds no credentials."""


@dataclass(frozen=True)
class Person:
    id: int
    username: str
    administrator: bool


@dataclass
class Source:
    """One legacy installation without its secrets, read once."""

    kind: str
    documents: dict[str, list[Document]] = field(default_factory=dict)
    counts: dict[str, int] = field(default_factory=dict)
    people: list[Person] = field(default_factory=list)
    access: list[tuple[int, int]] = field(default_factory=list)  # Person and vehicle.
    households: list[tuple[int, int]] = field(default_factory=list)  # Parent and child.
    unknown: list[str] = field(default_factory=list)
    # Records whose date is not at midnight. The legacy application only asks for a day.
    shifted: int = 0
    # The full moment behind a day, by table, number and field, if it was not midnight.
    moments: dict[tuple[str, int, str], datetime] = field(default_factory=dict)

    def add(self, table: str, documents: list[Document]) -> None:
        for document in documents:
            for name in _DATES if table not in _TEMPLATES else ():
                if name in document:
                    moment = document[name]
                    if moment is not None and moment.time() != time.min:
                        self.shifted += name == "Date"
                        self.moments[table, document["Id"], name] = moment
                    document[name] = _day(moment)
        self.documents[table] = documents
        self.counts[table] = len(documents)


def read_litedb(path: Path, zone: tzinfo) -> Source:
    """Read cartracker.db. It stores each day as UTC, so the zone of the old server matters."""
    source = Source("litedb")
    try:
        database = LiteDb.open(path)
        if "vehicles" not in database.collections and "userrecords" not in database.collections:
            raise SourceError(f"{path} is not a LubeLogger database.")
        for table in READ:
            source.add(table, [_plain(d, zone) for d in database.documents(table)])
        for table in COUNTED:
            source.counts[table] = database.count(table)
        source.people = [
            Person(int(found["_id"]), str(found.get("UserName") or ""), bool(found.get("IsAdmin")))
            for found in database.documents("userrecords", ("_id", "UserName", "IsAdmin"))
        ]
        source.access = [
            (int(found["_id"]["UserId"]), int(found["_id"]["VehicleId"]))
            for found in database.documents("useraccessrecords", ("_id",))
        ]
        source.households = [
            (int(found["_id"]["ParentUserId"]), int(found["_id"]["ChildUserId"]))
            for found in database.documents("userhouseholdrecords", ("_id",))
        ]
    except LiteDbError as error:
        raise SourceError(str(error)) from error
    except (KeyError, TypeError, ValueError, AttributeError) as error:
        raise SourceError(f"{path} holds records in an unexpected form.") from error
    source.unknown = sorted(set(database.collections) - KNOWN)
    _count_accounts(source)
    return source


def read_postgres(conninfo: str) -> Source:
    """Read the schema "app" in one read-only transaction, so nothing changes in between."""
    try:
        given = conninfo_to_dict(conninfo)
    except psycopg.ProgrammingError:
        given = {}
    if not given:
        # The parser's own message can repeat a password, and so can the exception behind it.
        raise SourceError(
            "The address of the PostgreSQL source is not valid. Write it as "
            "postgresql://user:password@host/database."
        ) from None
    try:
        with psycopg.connect(
            conninfo,
            connect_timeout=int(given.get("connect_timeout") or 5),
            application_name="odometrix-preview",
        ) as connection:
            connection.read_only = True
            connection.isolation_level = IsolationLevel.REPEATABLE_READ
            set_json_loads(partial(json.loads, parse_float=Decimal), connection)
            source = _read_tables(connection)
            connection.rollback()
    except psycopg.Error as error:
        reason = str(error).strip().splitlines()[0] if str(error).strip() else "no reason given"
        raise SourceError(f"Could not read the PostgreSQL source: {reason}") from error
    except (KeyError, TypeError, ValueError, AttributeError) as error:
        raise SourceError("The PostgreSQL source holds records in an unexpected form.") from error
    _count_accounts(source)
    return source


def _read_tables(connection: "psycopg.Connection[tuple[Any, ...]]") -> Source:
    source = Source("postgresql")
    # Waiting for a lock would also hold up the legacy application behind it.
    connection.execute("SET LOCAL lock_timeout = '5s'")
    present = {
        name
        for (name,) in connection.execute(
            "SELECT relname FROM pg_catalog.pg_class c "
            "JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace "
            "WHERE n.nspname = 'app' AND c.relkind IN ('r', 'p')"
        )
    }
    if "vehicles" not in present:
        raise SourceError("That database is not a LubeLogger database. It has no app.vehicles.")

    def rows(table: str, *columns: str) -> list[tuple[Any, ...]]:
        """The named columns only. A table that an older version lacks is empty."""
        if table not in present:
            return []
        query = sql.SQL("SELECT {} FROM {} ORDER BY {}").format(
            sql.SQL(", ").join(map(sql.Identifier, columns)),
            sql.Identifier("app", table),
            sql.Identifier(columns[0]),
        )
        return connection.execute(query).fetchall()

    # The columns count, because the document can lag behind them after a failed save.
    source.add("vehicles", [dict(d) | {"Id": n} for n, d in rows("vehicles", "id", "data")])
    for table in BY_VEHICLE:
        found = rows(table, "id", "vehicleid", "data")
        read = dict if table in _TEMPLATES else _parsed
        source.add(table, [read(d) | {"Id": n, "VehicleId": v} for n, v, d in found])
    source.add(CUSTOM_FIELDS, [dict(d) | {"Id": n} for n, d in rows(CUSTOM_FIELDS, "id", "data")])
    for table in COUNTED:
        source.counts[table] = len(rows(table, "id"))
    source.people = [
        Person(number, name, bool(administrator))
        for number, name, administrator in rows("userrecords", "id", "username", "isadmin")
    ]
    source.access = [(u, v) for u, v in rows("useraccessrecords", "userid", "vehicleid")]
    source.households = [
        (p, c) for p, c in rows("userhouseholdrecords", "parentuserid", "childuserid")
    ]
    source.unknown = sorted(present - KNOWN)
    return source


def _count_accounts(source: Source) -> None:
    source.counts["userrecords"] = len(source.people)
    source.counts["useraccessrecords"] = len(source.access)
    source.counts["userhouseholdrecords"] = len(source.households)


def _plain(document: Document, zone: tzinfo) -> Document:
    """A LiteDB document as PostgreSQL would hold it, with moments in the old server's time."""
    plain: Document = {}
    for name, value in document.items():
        if name in ENUMS:
            numbers = ENUMS[name]
            if isinstance(value, list):
                value = [numbers.get(item, item) for item in value]
            else:
                value = numbers.get(value, value)
        elif isinstance(value, datetime):
            value = _local(value, zone)
        elif isinstance(value, dict):
            value = _plain(value, zone)
        elif isinstance(value, list):
            value = [_plain(item, zone) if isinstance(item, dict) else item for item in value]
        plain["Id" if name == "_id" else name] = value
    return plain


def _local(moment: datetime, zone: tzinfo) -> datetime:
    try:
        return moment.astimezone(zone).replace(tzinfo=None)
    except OverflowError:  # The first and last moments there are.
        return moment.replace(tzinfo=None)


def _parsed(document: Mapping[str, Any]) -> Document:
    return dict(document) | {
        name: datetime.fromisoformat(document[name]).replace(tzinfo=None)
        for name in _DATES
        if document.get(name)
    }


def _day(moment: datetime | None) -> date | None:
    """The day alone. The legacy application stores the year 1 when it has none."""
    return None if moment is None or moment.year == 1 else moment.date()
