"""A migration preview tells what is in the source, asks what it cannot know and changes nothing."""

import hashlib
import io
import json
import os
from collections.abc import Callable, Iterator
from datetime import UTC, timedelta
from decimal import Decimal
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

import psycopg
import pytest
from django.core.management import CommandError, call_command
from django.db import DatabaseError, connection
from django.utils import timezone
from PIL import Image
from psycopg import sql

from apps.accounts.models import User
from apps.garages.services import ensure_personal_garage
from apps.legacy import preview, sources
from apps.legacy.media import FileState, Media
from apps.legacy.preview import Choices, build
from apps.legacy.report import as_json, as_text
from apps.legacy.sources import Source, SourceError, read_litedb, read_postgres

LEGACY = Path(__file__).resolve().parents[2] / "fixtures" / "legacy"
KINDS = ("litedb", "postgresql")
SECRETS = ("synthetic-password-hash", "synthetic-token", "synthetic-api-key", "@example.com")
READER = "legacy_reader"
MAPPED = ("--user", "sari=sari", "budi=budi", "--vehicle", "1=sari")
Preview = Callable[..., Any]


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


@pytest.fixture(scope="session")
def legacy_databases(django_db_setup: None) -> Iterator[None]:
    """The PostgreSQL sources as databases of their own, and somebody who may read no secret."""
    with psycopg.connect(address("postgres"), autocommit=True) as admin:
        password = sql.Literal(connection.settings_dict["PASSWORD"])
        admin.execute(sql.SQL("CREATE ROLE {} LOGIN PASSWORD {}").format(
            sql.Identifier(READER), password))  # fmt: skip
        for source in ("primary", "sparse"):
            admin.execute(f"CREATE DATABASE legacy_{source}")
            with psycopg.connect(address(f"legacy_{source}")) as legacy:
                legacy.execute((LEGACY / source / "postgres.sql").read_text())
                legacy.execute(f"""
                    GRANT USAGE ON SCHEMA app TO {READER};
                    GRANT SELECT ON ALL TABLES IN SCHEMA app TO {READER};
                    REVOKE SELECT ON app.userrecords, app.tokenrecords, app.apikeyrecords,
                        app.userconfigrecords, app.userhouseholdrecords FROM {READER};
                    GRANT SELECT (id, username, isadmin) ON app.userrecords TO {READER};
                    GRANT SELECT (id) ON app.tokenrecords, app.apikeyrecords,
                        app.userconfigrecords TO {READER};
                    GRANT SELECT (parentUserId, childUserId) ON app.userhouseholdrecords
                        TO {READER};
                """)
        yield
        for source in ("primary", "sparse"):
            admin.execute(f"DROP DATABASE legacy_{source} WITH (FORCE)")
        admin.execute(f"DROP ROLE {READER}")


@pytest.fixture
def people(db: None) -> tuple[User, User]:
    found = User.objects.create_user("sari"), User.objects.create_user("budi")
    for user in found:
        ensure_personal_garage(user)
    return found


@pytest.fixture
def run(legacy_databases: None, monkeypatch: pytest.MonkeyPatch) -> Preview:
    """Run the command as an operator does. Returns its report, whether or not it is ready."""

    def command(kind: str, source: str, *options: str, text: bool = False) -> Any:
        database = ["--postgres"]
        if kind == "litedb":
            database = ["--litedb", str(data(source) / "cartracker.db")]
        monkeypatch.setenv("ODX_LEGACY_DATABASE", address(f"legacy_{source}", READER))
        out = io.StringIO()
        form = [] if text else ["--json"]
        arguments = [*database, "--media", str(data(source)), *form, *options]
        try:
            call_command("preview_legacy", *arguments, stdout=out)
        except CommandError as error:
            assert "no owner yet. Nothing was changed." in str(error)
            undecided = True
        else:
            undecided = False
        if text:
            return out.getvalue()
        report = json.loads(out.getvalue())
        assert report["ready"] is not undecided
        return report

    return command


def litedb(source: str = "primary") -> Source:
    return read_litedb(data(source) / "cartracker.db", UTC)


def plan(source: Source, root: Path | None = None, **choices: Any) -> preview.Preview:
    media = Media(root or data("primary"), 25 * 1024 * 1024)
    return build(source, media, Choices(**choices))


def codes(report: Any) -> dict[int, str]:
    return {problem["vehicle"]: problem["code"] for problem in report["problems"]}


# What it shows


@pytest.mark.parametrize("kind", KINDS)
@pytest.mark.parametrize("source", ["primary", "sparse"])
def test_the_counts_agree_with_what_the_source_holds(
    run: Preview, db: None, kind: str, source: str
) -> None:
    report, known = run(kind, source), facts(source)
    counts = report["source"]["counts"]
    assert {t: counts[t] for t in known["tables"]} == known["tables"]
    assert [v["name"] for v in report["vehicles"]] == [v["name"] for v in known["vehicles"]]
    for found, expected in zip(report["vehicles"], known["vehicles"], strict=True):
        assert found["archived"] is bool(expected["sold"])
        assert found["source_records"] == {t: n for t, n in expected["records"].items() if n}
        # Every record has exactly one destination.
        assert sum(found["records"].values()) == sum(expected["records"].values())
        assert Decimal(found["spending"]) == sum(map(Decimal, expected["cost"].values()))
        days = found["first_date"], found["last_date"]
        assert days == (expected["first_date"], expected["last_date"])


def test_each_record_has_the_destination_the_plan_promises(run: Preview, db: None) -> None:
    avanza, _, _, electric, _ = run("litedb", "primary")["vehicles"]
    assert avanza["records"] == {
        "fuel": 115,
        "maintenance": 12,
        "expense": 11,
        "reading": 63,
        "note": 1,
        "reminder": 2,
        "planned_work": 1,
        "archive": 5,  # The finished plan, stock, two pieces of equipment and an inspection.
    }
    assert electric["records"]["charging"] == 87
    assert "fuel" not in electric["records"]


@pytest.mark.parametrize("source", ["primary", "sparse"])
def test_both_databases_give_the_same_preview(
    run: Preview, people: tuple[User, User], source: str
) -> None:
    options = MAPPED if source == "primary" else ("--user", "rina=sari")
    first, second = (run(kind, source, *options) for kind in KINDS)
    assert (first["source"].pop("kind"), second["source"].pop("kind")) == KINDS
    assert first == second
    assert first["ready"]


@pytest.mark.parametrize("kind", KINDS)
def test_unsupported_fields_name_their_records(run: Preview, db: None, kind: str) -> None:
    found = {
        (f["table"], f["field"]): (f["outcome"], f["records"])
        for f in run(kind, "primary")["unsupported_fields"]
    }
    scenarios = facts("primary")["scenarios"]
    assert found[("taxrecords", "IsRecurring")] == (
        "archived", scenarios["recurring-tax"]["taxrecords"],
    )  # fmt: skip
    assert found[("servicerecords", "RequisitionHistory")] == (
        "archived", scenarios["itemized-invoice"]["servicerecords"],
    )  # fmt: skip
    assert found[("reminderrecords", "UseCustomThresholds")] == (
        "archived", scenarios["custom-interval"]["reminderrecords"],
    )  # fmt: skip
    assert found[("vehicles", "HasOdometerAdjustment")] == ("archived", [2])
    assert found[("vehicles", "ExtraFields: Tyre size")] == ("archived", [1])
    assert found[("notes", "Pinned")] == ("archived", [1])
    assert found[("odometerrecords", "InitialMileage")][0] == "left_out"
    # Fields that nobody used are no news.
    assert ("vehicles", "MapLocation") not in found
    assert ("gasrecords", "StartingSoc") not in found
    # What is archived whole loses no field.
    assert not {"supplyrecords", "equipmentrecords", "inspectionrecords"} & {t for t, _ in found}


def test_a_field_from_another_version_is_reported(db: None) -> None:
    source = litedb()
    source.documents["servicerecords"][0]["WarrantyUntil"] = "2027-01-01"
    source.unknown.append("tirerecords")
    report = as_json(plan(source))
    assert {
        "table": "servicerecords",
        "field": "WarrantyUntil",
        "outcome": "archived",
        "reason": "Nothing in the app corresponds to it.",
        "records": [1],
    } in report["unsupported_fields"]
    assert ("unknown_table", "tirerecords") in {
        (finding["code"], finding["table"]) for finding in report["findings"]
    }


@pytest.mark.parametrize("kind", KINDS)
def test_uncertain_values_are_pointed_out(run: Preview, db: None, kind: str) -> None:
    found = {(f["code"], f["table"]): f["records"] for f in run(kind, "primary")["findings"]}
    scenarios = facts("primary")["scenarios"]
    assert found[("unclear_date", "vehicles")] == scenarios["locale-date"]["vehicles"]
    assert found[("no_cost", "gasrecords")] == scenarios["unknown-cost"]["gasrecords"]
    assert found[("no_reading", "gasrecords")] == scenarios["missing-reading"]["gasrecords"]
    assert found[("no_date", "notes")] == [1, 2, 3, 4]


def test_records_the_app_cannot_store_are_pointed_out(db: None) -> None:
    source = litedb()
    first, second, third = source.documents["servicerecords"][:3]
    first["Description"] = "x" * 201
    second["Cost"] = Decimal(-1)
    third["VehicleId"] = 77
    source.documents["vehicles"][0]["Make"] = "x" * 61
    result = plan(source)
    found = {(f.code, f.table): f.records for f in result.findings}
    assert found[("too_long", "servicerecords")] == [1]
    assert found[("below_zero", "servicerecords")] == [2]
    assert found[("no_vehicle", "servicerecords")] == [3]
    assert found[("too_long", "vehicles")] == [1]
    assert result.unassigned == {"archive": 1}


def test_the_wrong_time_zone_shows(db: None) -> None:
    """LiteDB holds midnight in the zone of the old server. The fixtures were written in UTC."""
    source = read_litedb(data("primary") / "cartracker.db", ZoneInfo("Asia/Jakarta"))
    (finding,) = [f for f in plan(source).findings if f.code == "not_midnight"]
    assert "--time-zone" in finding.message
    assert not [f for f in plan(litedb()).findings if f.code == "not_midnight"]


# Owners


@pytest.mark.parametrize("kind", KINDS)
def test_a_shared_vehicle_waits_for_a_decision(
    run: Preview, people: tuple[User, User], kind: str
) -> None:
    assert codes(run(kind, "primary")) == {
        1: "ambiguous_owner",
        **dict.fromkeys((2, 3, 4, 5), "unmapped_person"),
    }
    report = run(kind, "primary", "--user", "sari=sari", "budi=budi")
    assert codes(report) == {1: "ambiguous_owner"}
    assert "“sari” and “budi” share “Toyota Avanza 1.5 G”" in report["problems"][0]["message"]
    assert [v["owner"] for v in report["vehicles"]] == [None, "sari", "budi", "sari", "sari"]


def test_a_decision_settles_it(run: Preview, people: tuple[User, User]) -> None:
    sari, budi = people
    report = run("litedb", "primary", *MAPPED)
    avanza = report["vehicles"][0]
    assert (avanza["owner"], avanza["chosen"]) == ("sari", True)
    assert avanza["access"] == ["sari", "budi"]
    assert avanza["without_access_afterwards"] == ["budi"]
    # Budi sees the XSR through the household alone, which makes nobody its owner.
    assert report["vehicles"][1]["access"] == ["sari", "budi"]
    assert not report["vehicles"][1]["chosen"]
    assert {g["id"]: (g["vehicles_now"], g["vehicles_added"]) for g in report["garages"]} == {
        str(sari.personal_garage.pk): (0, 4),
        str(budi.personal_garage.pk): (0, 1),
    }


def test_two_legacy_users_can_be_one_person(run: Preview, people: tuple[User, User]) -> None:
    report = run("litedb", "primary", "--user", "sari=sari", "budi=SARI")
    assert report["ready"]
    assert {v["owner"] for v in report["vehicles"]} == {"sari"}
    assert not any(v["without_access_afterwards"] for v in report["vehicles"])


def test_vehicles_of_nobody_need_an_owner(people: tuple[User, User]) -> None:
    """Without sign-in, or for its root user, the legacy application notes no owner at all."""
    source = litedb("sparse")
    source.people.clear()
    source.access.clear()
    result = plan(source)
    assert [problem.code for problem in result.problems] == ["no_owner"]
    assert "--vehicle 1=ACCOUNT" in result.problems[0].message
    assert plan(source, vehicles={1: "sari"}).ready


@pytest.mark.parametrize(
    ("options", "reason"),
    [
        (("--user", "tono=sari"), "The source has no user “tono”"),
        (("--user", "sari=nobody"), "No Odometrix account is named “nobody”"),
        (("--vehicle", "9=sari"), "The source has no vehicle 9"),
        (("--user", "sari=visitor"), "temporary or turned off"),
        (("--user", "sari=newcomer"), "has no garage yet"),
        (("--user", "sari=sari", "sari=budi"), "Name each user only once"),
        (("--time-zone", "Mars/Olympus"), "No time zone is named"),
        (("--user", "sari"), "does not look like NAME=ACCOUNT"),
        (("--vehicle", "x=sari"), "is not the number of a vehicle"),
    ],
)
def test_choices_must_name_what_exists(
    people: tuple[User, User], options: tuple[str, ...], reason: str
) -> None:
    User.objects.create_user("visitor", expires_at=timezone.now() + timedelta(hours=1))
    User.objects.create_user("newcomer")
    source = ("--litedb", str(data("primary") / "cartracker.db"), "--media", str(data("primary")))
    with pytest.raises(CommandError, match=reason):
        call_command("preview_legacy", *source, *options, stdout=io.StringIO())


# Files


@pytest.mark.parametrize("kind", KINDS)
def test_missing_and_unsupported_files_are_listed(run: Preview, db: None, kind: str) -> None:
    files = run(kind, "primary")["files"]
    assert files["states"] == {"ready": 6, "missing": 1, "unsupported": 1}
    assert files["unreferenced"] == 0
    problems = {p["state"]: p for p in files["problems"]}
    assert [problems["missing"]["location"]] == facts("primary")["missing_files"]
    assert (problems["missing"]["table"], problems["missing"]["record"]) == ("servicerecords", 16)
    assert problems["unsupported"]["table"] == "vehicles"  # An SVG in place of a photo.


def test_files_are_judged_by_what_they_are(tmp_path: Path) -> None:
    root, outside = tmp_path / "data", tmp_path / "secret.pdf"
    (root / "documents").mkdir(parents=True)
    outside.write_bytes(b"%PDF-1.4")
    (root / "documents" / "way-out.pdf").symlink_to(outside)
    (root / "documents" / "text.pdf").write_bytes(b"hello")
    (root / "documents" / "big.pdf").write_bytes(b"%PDF-1.4" + bytes(200_000))
    (root / "documents" / "spare.pdf").write_bytes(b"%PDF-1.4")
    Image.new("RGB", (8, 8)).save(root / "documents" / "photo.pdf", "PNG")
    (root / "images").symlink_to(tmp_path, target_is_directory=True)
    media = Media(root, 100_000)
    for location, state in {
        "/documents/photo.pdf": FileState.READY,
        "/documents/text.pdf": FileState.UNSUPPORTED,
        "/documents/big.pdf": FileState.TOO_LARGE,
        "/documents/gone.pdf": FileState.MISSING,
        "/documents/way-out.pdf": FileState.OUTSIDE,
        "/documents/../../secret.pdf": FileState.OUTSIDE,
        "/documents/\0.pdf": FileState.MISSING,
        "/documents": FileState.MISSING,
        "": FileState.MISSING,
        "https://someone:hunter2@example.com/a.pdf": FileState.LINK,
    }.items():
        assert media.state(location) is state, location
    assert media.unreferenced() == 1


def test_the_wrong_media_directory_shows(db: None, tmp_path: Path) -> None:
    source = litedb()
    link = {"Name": "Scan", "Location": "https://someone:hunter2@example.com/a.pdf"}
    source.documents["notes"][0]["Files"] = [link]
    result = plan(source, tmp_path)
    assert result.files == {FileState.MISSING: 8, FileState.LINK: 1}
    assert "no_media" in {finding.code for finding in result.findings}
    assert "hunter2" not in as_text(result) + json.dumps(as_json(result))


# What stays behind


@pytest.mark.parametrize("kind", KINDS)
def test_no_secret_leaves_the_source(run: Preview, people: tuple[User, User], kind: str) -> None:
    """PostgreSQL is read as somebody who may not even see the secret columns."""
    report = run(kind, "primary", *MAPPED)
    assert report["excluded"] == {
        "passwords": 2,
        "tokens": 1,
        "api_keys": 1,
        "administrator_grants": 1,
        "household_grants": 1,
        "preferences": 2,
    }
    read = litedb() if kind == "litedb" else read_postgres(address("legacy_primary"))
    everything = json.dumps(report) + run(kind, "primary", *MAPPED, text=True) + repr(read)
    script = (LEGACY / "primary" / "postgres.sql").read_text()
    for secret in SECRETS:
        assert secret in script
        assert secret not in everything
    assert not User.objects.filter(is_superuser=True).exists()


def test_names_cannot_control_the_terminal(db: None) -> None:
    source = litedb()
    source.documents["vehicles"][0]["Model"] = "\x1b[2JAvanza 👨‍👩‍👧"
    text = as_text(plan(source))
    assert "\x1b" not in text
    assert "👨‍👩‍👧" in text


# Nothing changes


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


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("kind", KINDS)
@pytest.mark.parametrize("options", [(), MAPPED])
def test_a_preview_changes_neither_installation(
    run: Preview, people: tuple[User, User], media: Path, kind: str, options: tuple[str, ...]
) -> None:
    def everything() -> Any:
        own = str(connection.settings_dict["NAME"])
        return rows_of("legacy_primary"), rows_of(own), files_of(data("primary"))

    before = everything()
    assert before[0]["app.gasrecords"]
    assert before[1]["public.accounts_user"]
    run(kind, "primary", *options)
    assert everything() == before
    assert not media.exists()


def test_a_source_that_allows_no_writing_is_enough(db: None, tmp_path: Path) -> None:
    root = tmp_path / "data"
    root.mkdir()
    (root / "cartracker.db").write_bytes((data("sparse") / "cartracker.db").read_bytes())
    (root / "cartracker.db").chmod(0o400)
    root.chmod(0o500)
    try:
        assert plan(read_litedb(root / "cartracker.db", UTC), root).vehicles
        assert os.listdir(root) == ["cartracker.db"]
    finally:
        root.chmod(0o700)


def test_postgresql_itself_refuses_writes_to_the_source(
    legacy_databases: None, monkeypatch: pytest.MonkeyPatch
) -> None:
    def write(source: "psycopg.Connection[Any]") -> Source:
        source.execute("DELETE FROM app.vehicles")
        return Source("postgresql")

    monkeypatch.setattr(sources, "_read_tables", write)
    with pytest.raises(SourceError, match="read-only transaction"):
        read_postgres(address("legacy_primary"))


@pytest.mark.django_db(transaction=True)
def test_postgresql_itself_refuses_writes_to_this_installation(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(preview._Builder, "run", lambda _: User.objects.create_user("intruder"))
    with pytest.raises(DatabaseError, match="read-only transaction"):
        plan(litedb())
    assert not User.objects.exists()
    User.objects.create_user("sari")  # Only the preview was read-only.


# Sources that cannot be read


def test_an_older_version_without_some_tables_can_be_read(legacy_databases: None) -> None:
    with psycopg.connect(address("legacy_sparse")) as legacy:
        legacy.execute("ALTER TABLE app.inspectionrecords RENAME TO tirerecords")
        legacy.commit()
        try:
            source = read_postgres(address("legacy_sparse"))
        finally:
            legacy.execute("ALTER TABLE app.tirerecords RENAME TO inspectionrecords")
            legacy.commit()
    assert source.counts["inspectionrecords"] == 0
    assert source.unknown == ["tirerecords"]


@pytest.mark.parametrize(
    "given",
    ["", "Host=db;Username=app;Password=hunter2;Database=app", "postgresql://app:hunter2@[db/app"],
)
def test_a_malformed_address_is_not_repeated(given: str) -> None:
    with pytest.raises(SourceError, match="is not valid") as caught:
        read_postgres(given)
    assert "hunter2" not in str(caught.value)
    assert caught.value.__cause__ is None
    assert caught.value.__context__ is None


def test_an_unreachable_or_foreign_database_is_refused(legacy_databases: None) -> None:
    with pytest.raises(SourceError, match="Could not read the PostgreSQL source") as caught:
        read_postgres("postgresql://app:hunter2@127.0.0.1:1/app")
    assert "hunter2" not in str(caught.value)
    with pytest.raises(SourceError, match="not a LubeLogger database"):
        read_postgres(address("postgres"))


def test_a_missing_file_or_directory_is_refused(db: None, tmp_path: Path) -> None:
    for database, root, reason in (
        (tmp_path / "cartracker.db", tmp_path, "does not exist"),
        (data("primary") / "cartracker.db", tmp_path / "gone", "is not a directory"),
        (LEGACY / "README.md", tmp_path, "not a LiteDB 5 file"),
    ):
        with pytest.raises(CommandError, match=reason):
            call_command("preview_legacy", "--litedb", str(database), "--media", str(root))
