"""The synthetic legacy sources are current, coherent and free of private data."""

import hashlib
import importlib.util
import json
import re
from decimal import Decimal
from pathlib import Path
from typing import Any

import pytest
from django.db import connection

LEGACY = Path(__file__).resolve().parents[2] / "fixtures" / "legacy"
SOURCES = ("primary", "sparse")
COSTED = ("gasrecords", "servicerecords", "collisionrecords", "upgraderecords", "taxrecords")


def generator() -> Any:
    spec = importlib.util.spec_from_file_location("legacy_generate", LEGACY / "generate.py")
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def facts(source: str) -> Any:
    return json.loads((LEGACY / source / "facts.json").read_text())


def query(sql: str, *parameters: Any) -> list[tuple[Any, ...]]:
    with connection.cursor() as cursor:
        cursor.execute(sql, parameters)
        return list(cursor.fetchall())


def value(sql: str, *parameters: Any) -> Any:
    return query(sql, *parameters)[0][0]


@pytest.fixture(params=SOURCES)
def loaded(request: pytest.FixtureRequest, db: None) -> str:
    """The source's PostgreSQL script, run inside this test's transaction."""
    source: str = request.param
    with connection.cursor() as cursor:
        cursor.execute((LEGACY / source / "postgres.sql").read_text())
    return source


def test_the_committed_files_are_current_and_repeatable() -> None:
    first, second = generator(), generator()
    for make_first, make_second in zip(first.SOURCES, second.SOURCES, strict=True):
        expected = first.outputs(make_first())
        assert expected == second.outputs(make_second())
        for path, content in expected.items():
            assert path.read_bytes() == content, f"{path} is stale. Run tools/legacy-fixtures.sh."


@pytest.mark.parametrize("source", SOURCES)
def test_the_litedb_file_was_built_from_the_current_records(source: str) -> None:
    content = (LEGACY / source / "data" / "cartracker.db").read_bytes()
    assert b"** This is a LiteDB file **" in content[:8192]
    built = json.loads((LEGACY / "litedb" / "built.json").read_text())[source]
    message = "Run tools/legacy-fixtures.sh."
    assert built["documents_sha256"] == facts(source)["documents_sha256"], message
    assert built["file_sha256"] == hashlib.sha256(content).hexdigest(), message
    figures = (LEGACY / source / "lubelogger.json").read_bytes()
    assert built["figures_sha256"] == hashlib.sha256(figures).hexdigest(), message


def test_postgresql_agrees_with_the_facts(loaded: str) -> None:
    known = facts(loaded)
    for table, count in known["tables"].items():
        assert value(f"SELECT count(*) FROM app.{table}") == count, table
    for vehicle in known["vehicles"]:
        for table, count in vehicle["records"].items():
            sql = f"SELECT count(*) FROM app.{table} WHERE vehicleId = %s"
            assert value(sql, vehicle["id"]) == count
        for table in COSTED:
            sql = (
                f"SELECT coalesce(sum((data->>'Cost')::numeric), 0) FROM app.{table} "
                "WHERE vehicleId = %s"
            )
            assert value(sql, vehicle["id"]) == Decimal(vehicle["cost"][table])
        quantity = value(
            "SELECT coalesce(sum((data->>'Gallons')::numeric), 0) FROM app.gasrecords "
            "WHERE vehicleId = %s",
            vehicle["id"],
        )
        assert quantity == Decimal(vehicle["energy"]["quantity"])


def test_the_garage_covers_what_a_migration_must_handle() -> None:
    known = facts("primary")
    assert [vehicle["name"] for vehicle in known["vehicles"]] == [
        "Toyota Avanza 1.5 G",
        "Yamaha XSR 155",
        "Honda Vario 160",
        "Wuling Air EV Long Range",
        "Suzuki Ertiga GL",
    ]
    assert [bool(vehicle["sold"]) for vehicle in known["vehicles"]] == [False] * 4 + [True]
    assert known["vehicles"][3]["energy"]["unit"] == "kWh"
    years = int(known["as_of"][:4]) - int(min(v["first_date"] for v in known["vehicles"])[:4])
    assert years >= 5
    assert set(known["scenarios"]) >= {
        "partial-fill",
        "missed-fill",
        "charging",
        "itemized-invoice",
        "missing-reading",
        "odometer-replacement-adjusted",
        "odometer-replacement-unadjusted",
        "overdue",
        "planned-work",
        "unsupported",
        "missing-file",
        "ambiguous-owner",
        "credentials",
    }
    for table in (*COSTED, "notes", "reminderrecords", "planrecords", "odometerrecords"):
        assert known["tables"][table] > 0


def test_the_sparse_owner_logged_two_services_a_year_and_nothing_else() -> None:
    known = facts("sparse")
    (vehicle,) = known["vehicles"]
    assert {t: n for t, n in vehicle["records"].items() if n} == {"servicerecords": 6}
    assert set(vehicle["cost"].values()) == {"0"}
    assert (vehicle["first_date"][:4], vehicle["last_date"][:4]) == ("2023", "2025")


@pytest.mark.parametrize("loaded", ["primary"], indirect=True)
def test_scenarios_hold_what_their_names_say(loaded: str) -> None:
    scenarios = facts(loaded)["scenarios"]

    def matching(table: str, condition: str) -> list[int]:
        sql = f"SELECT id FROM app.{table} WHERE {condition} ORDER BY id"
        return [number for (number,) in query(sql)]

    electric = "vehicleId = 4"
    for name, table, condition in (
        ("partial-fill", "gasrecords", f"data->>'IsFillToFull' = 'false' AND NOT {electric}"),
        ("missed-fill", "gasrecords", "data->>'MissedFuelUp' = 'true'"),
        ("missing-reading", "gasrecords", "data->>'Mileage' = '0'"),
        ("charging", "gasrecords", electric),
        ("overdue", "reminderrecords", "data->>'Date' < '2026-07-01' AND vehicleId <> 5"),
        ("planned-work", "planrecords", "data->>'Progress' <> '3'"),
        ("archived", "vehicles", "data->>'SoldDate' <> ''"),
    ):
        assert scenarios[name][table] == matching(table, condition), name

    ((invoice, stock),) = query(
        "SELECT (data->>'Cost')::int, (data->'RequisitionHistory'->0->>'Cost')::int "
        "FROM app.servicerecords WHERE id = %s",
        *scenarios["itemized-invoice"]["servicerecords"],
    )
    assert 0 < stock < invoice


@pytest.mark.parametrize("loaded", ["primary"], indirect=True)
def test_every_kind_of_record_agrees_on_the_odometer(loaded: str) -> None:
    """Mileage only falls where the Ertiga's meter was swapped without an adjustment."""
    falls = query(
        """
        WITH readings AS (
            SELECT vehicleId, data->>'Date' AS day, (data->>'Mileage')::int AS km
            FROM (SELECT vehicleId, data FROM app.gasrecords
                  UNION ALL SELECT vehicleId, data FROM app.odometerrecords
                  UNION ALL SELECT vehicleId, data FROM app.servicerecords
                  UNION ALL SELECT vehicleId, data FROM app.inspectionrecords
                  UNION ALL SELECT vehicleId, data FROM app.upgraderecords) AS everything
            WHERE data->>'Mileage' <> '0'
        ), steps AS (
            SELECT vehicleId, day, km - lag(km) OVER (PARTITION BY vehicleId ORDER BY day, km) AS km
            FROM readings
        )
        SELECT vehicleId, day FROM steps WHERE km < 0
        """
    )
    assert falls == [(5, "2021-08-22T00:00:00")]


def test_files_exist_unless_declared_missing(loaded: str) -> None:
    known = facts(loaded)
    data = LEGACY / loaded / "data"
    for location, digest in known["files"].items():
        assert hashlib.sha256((data / location[1:]).read_bytes()).hexdigest() == digest
    script = (LEGACY / loaded / "postgres.sql").read_text()
    referenced = set(re.findall(r"/(?:documents|images)/[0-9a-f]+\.\w+", script))
    assert referenced == {*known["files"], *known["missing_files"]}
    for location in known["missing_files"]:
        assert not (data / location[1:]).exists()


@pytest.mark.parametrize("source", SOURCES)
def test_nothing_in_the_sources_is_private(source: str) -> None:
    script = (LEGACY / source / "postgres.sql").read_text()
    for address in re.findall(r"[\w.+-]+@[\w.-]+", script):
        assert address.endswith("@example.com")
    for plate in re.findall(r'"LicensePlate":"([^"]*)"', script):
        assert plate == "" or plate.endswith(" SYN")
    for password in re.findall(r"INSERT INTO app\.userrecords .*?VALUES \((.*)\);", script):
        assert "'synthetic-password-hash-" in password
    size = sum(p.stat().st_size for p in (LEGACY / source).rglob("*") if p.is_file())
    assert size < 1024 * 1024
