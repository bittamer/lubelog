"""The legacy archive holds everything but the secrets, proves it, and gives it back anywhere."""

import hashlib
import io
import json
import shutil
import zipfile
from collections.abc import Callable
from datetime import UTC, date, datetime
from decimal import Decimal
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

import psycopg
import pytest
from django.core.management import CommandError, call_command

from apps.accounts.models import User
from apps.legacy import archive, sources
from apps.legacy.archive import ArchiveError, Contents, compare, describe, read, write
from apps.legacy.media import Media
from apps.legacy.preview import Choices
from apps.legacy.sources import READ, Source, read_litedb, read_postgres

from .legacy_sources import (
    KINDS,
    LEGACY,
    MAPPED,
    READER,
    Import,
    address,
    arguments,
    data,
    facts,
    litedb,
)
from .test_legacy_reconcile import add, change

SECRETS = (b"synthetic-password-hash", b"synthetic-api-key", b"synthetic-token", b"example.com")
CHOSEN = Choices(distance_unit="km", fuel_unit="litre", currency="IDR")


def planned(source: Source | None = None, root: Path | None = None) -> Contents:
    return describe(source or litedb(), Media(root or data("primary"), 2**20), CHOSEN)


def lost(contents: Contents) -> list[tuple[str, str]]:
    return [(o.message, o.location) for o in contents.omissions if o.lost]


def show(path: Path, *options: str) -> Any:
    out = io.StringIO()
    call_command("read_legacy_archive", "--input", str(path), *options, stdout=out)
    return out.getvalue()


@pytest.fixture
def root(tmp_path: Path) -> Path:
    """A copy of the data directory with the database in it, that a test may change."""
    found = tmp_path / "data"
    shutil.copytree(data("primary"), found)
    return found


@pytest.fixture
def made(tmp_path: Path) -> Path:
    path = tmp_path / "legacy.zip"
    write(path, planned())
    return path


# What it holds


@pytest.mark.parametrize("name", ["primary", "sparse"])
def test_every_document_is_there_as_the_database_has_it(
    legacy_databases: None, tmp_path: Path, name: str
) -> None:
    """Compared with the raw JSON in PostgreSQL, which nothing of ours has touched."""
    path = tmp_path / "legacy.zip"
    media = Media(data(name), 2**20)
    write(path, describe(litedb(name), media, CHOSEN))

    def plain(value: Any) -> Any:
        if isinstance(value, dict):
            return {key: plain(inner) for key, inner in value.items()}
        if isinstance(value, list):
            return [plain(inner) for inner in value]
        if isinstance(value, str):
            return value.removesuffix("T00:00:00") or None
        return value

    with (
        psycopg.connect(address(f"legacy_{name}")) as database,
        zipfile.ZipFile(path) as opened,
    ):
        tables = facts(name)["tables"]
        for table in READ:
            held = json.loads(opened.read(f"records/{table}.json"))
            if table not in tables:  # Templates, which the fixtures have none of.
                assert held == []
                continue
            query = f"SELECT data FROM app.{table} ORDER BY id"
            raw = [plain(document) for (document,) in database.execute(query)]
            assert len(raw) == tables[table]
            assert held == raw, table


def test_both_databases_give_the_same_archive(legacy_databases: None, tmp_path: Path) -> None:
    media = Media(data("primary"), 2**20)
    other = read_postgres(address("legacy_primary", READER))
    contents = []
    for name, source in (("one", litedb()), ("two", other)):
        path = tmp_path / f"{name}.zip"
        write(path, describe(source, media, CHOSEN))
        found = read(path)
        found.manifest.pop("created_at")
        contents.append(found)
    assert contents[0] == contents[1]


def test_unsupported_data_can_be_found_again(made: Path) -> None:
    """No database is there, which pytest makes sure of."""
    (oil,) = json.loads(show(made, "--show", "supplyrecords"))
    assert oil["record"]["PartNumber"] == "SYN-0W20-4"
    assert oil["record"]["RequisitionHistory"][0]["Description"] == "Servis 30.000 km"
    tyres = json.loads(show(made, "--show", "equipmentrecords", "--vehicle", "1"))
    assert [(t["record"]["Description"], t["record"]["IsEquipped"]) for t in tyres] == [
        ("Roof box", False), ("All-season tyres", True),
    ]  # fmt: skip
    assert json.loads(show(made, "--show", "equipmentrecords", "--vehicle", "2")) == []
    (inspection,) = json.loads(show(made, "--show", "inspectionrecords"))
    assert inspection["record"]["Results"][0]["Notes"] == "About 3 mm left"
    (avanza,) = json.loads(show(made, "--show", "vehicles", "--vehicle", "1"))
    assert avanza["record"]["ExtraFields"][0]["Value"] == "195/60 R16"
    assert avanza["files"][0]["file"].startswith("files/images/")
    (definition,) = json.loads(show(made, "--show", "extrafields"))
    assert definition["record"]["ExtraFields"][0]["Name"] == "Station"
    plans = json.loads(show(made, "--show", "planrecords"))
    assert [plan["record"]["Progress"] for plan in plans] == [1, 0, 3]
    assert read(made).manifest["codes"]["Progress"]["Done"] == 3


def test_it_unpacks_to_the_original_files(made: Path, tmp_path: Path) -> None:
    target = tmp_path / "unpacked"
    assert f"Unpacked into {target}" in show(made, "--extract", str(target))
    for location, digest in facts("primary")["files"].items():
        found = target / f"files{location}"
        assert hashlib.sha256(found.read_bytes()).hexdigest() == digest
        assert found.stat().st_mode & 0o777 == 0o600
    assert "It is private." in (target / "README.txt").read_text()
    assert json.loads((target / "records/supplyrecords.json").read_text())[0]["Quantity"] == 4
    assert target.stat().st_mode & 0o777 == 0o700
    with pytest.raises(CommandError, match="is not an empty directory"):
        show(made, "--extract", str(target))
    assert made.stat().st_mode & 0o777 == 0o600


def test_it_says_what_it_does_not_hold(made: Path) -> None:
    text = show(made)
    assert "The archive is intact." in text
    for left_out in ("Passwords and email addresses: 2", "Tokens: 1", "API keys: 1"):
        assert left_out in text
    assert facts("primary")["missing_files"][0] in text


# What stays out


@pytest.mark.parametrize("kind", KINDS)
def test_no_credential_is_in_it(
    import_: Import, people: tuple[User, User], tmp_path: Path, kind: str
) -> None:
    import_(kind, *MAPPED)
    path, target = tmp_path / "a.zip", tmp_path / "unpacked"
    call_command(
        "reconcile_legacy", *arguments(kind, "primary"), *MAPPED, "--archive", str(path),
        "--accept-lost-files", "1", stdout=io.StringIO(),
    )  # fmt: skip
    show(path, "--extract", str(target))
    everything = [file.read_bytes() for file in target.rglob("*") if file.is_file()]
    assert len(everything) > 20
    raw = (LEGACY / "primary/data/cartracker.db").read_bytes()
    for secret in SECRETS:
        assert secret in raw
        assert not any(secret in content for content in everything)
    assert not any(b"IsAdmin" in content for content in everything)


def test_copies_of_the_database_stay_out(root: Path) -> None:
    """LubeLogger's own backups are ZIP files with the database and its settings."""
    documents = root / "documents"
    shutil.copy(root / "cartracker.db", documents / "old.bin")
    (documents / "userConfig.json").write_text("{}")
    with zipfile.ZipFile(documents / "backup.zip", "w") as backup:
        backup.write(root / "cartracker.db", "data/cartracker.db")
    with zipfile.ZipFile(documents / "windows.zip", "w") as backup:
        backup.writestr(r"data\userConfig.json", "{}")
    with zipfile.ZipFile(documents / "manual.zip", "w") as harmless:
        harmless.writestr("manual.txt", "Turn left.")
    (documents / "link.pdf").symlink_to(root / "cartracker.db")
    source = litedb()
    for location in ("/cartracker.db", "/documents/../cartracker.db", "/documents/link.pdf"):
        add(source, "equipmentrecords", 1, Files=[{"Name": "x", "Location": location}])
    contents = planned(source, root)
    assert {name for name in contents.files if "documents" in name and "pdf" not in name} == {
        "files/documents/manual.zip"
    }
    secret = "A file that is or holds a copy of the database or its settings, with secrets."
    beside = "A file that is in neither images/ nor documents/."
    assert sorted(lost(contents)) == [
        (beside, "/cartracker.db"),
        ("A file that is missing.", facts("primary")["missing_files"][0]),
        (secret, "/documents/backup.zip"),
        (secret, "/documents/old.bin"),
        (secret, "/documents/userConfig.json"),
        (secret, "/documents/windows.zip"),
    ]


@pytest.mark.parametrize("label", ["API Key", "api-key", "Access Key", "Private_key", "E-mail"])
def test_private_custom_fields_are_omitted(label: str) -> None:
    source = litedb()
    change(source, "vehicles", 1, ExtraFields=[{"Name": label, "Value": "sensitive"}])
    assert planned(source).records["vehicles"][0]["ExtraFields"] == [{"Name": label}]


def test_addresses_and_secret_fields_are_cut(tmp_path: Path) -> None:
    source = litedb()
    link = "https://sari:hunter2@files.example.org/s/receipt.pdf?signature=abc#page"
    change(source, "servicerecords", 1, Files=[{"Name": "Receipt", "Location": link}])
    change(
        source, "vehicles", 1,
        ExtraFields=[{"Name": "App password", "Value": "hunter2"}, {"Name": "Hue", "Value": "7"}],
        WebhookToken="hunter2",
    )  # fmt: skip
    path = tmp_path / "a.zip"
    contents = write(path, planned(source))
    assert contents.records["servicerecords"][0]["Files"][0]["Location"] == (
        "https://files.example.org/s/receipt.pdf"
    )
    avanza = contents.records["vehicles"][0]
    assert avanza["ExtraFields"] == [{"Name": "App password"}, {"Name": "Hue", "Value": "7"}]
    assert "WebhookToken" not in avanza
    show(path, "--extract", str(tmp_path / "out"))
    for file in (tmp_path / "out").rglob("*.json"):
        assert "hunter2" not in file.read_text() and "signature" not in file.read_text()
    said = {(o.code, o.table, o.records) for o in planned(source).omissions if not o.lost}
    assert {
        ("web_address", "servicerecords", (1,)), ("secret_field", "vehicles", (1,)),
    } <= said  # fmt: skip


# Values that are easy to lose


def test_numbers_and_moments_stay_exact(tmp_path: Path) -> None:
    source = litedb()
    exact = Decimal("12345678901234567.123456789")
    change(source, "supplyrecords", 1, Cost=exact, Quantity=Decimal("0.1"), Notes="naïve 🔑")
    source.moments["planrecords", 1, "DateCreated"] = datetime(2026, 5, 4, 13, 7, 9)
    contents = write(tmp_path / "a.zip", planned(source))
    oil = contents.records["supplyrecords"][0]
    assert (oil["Cost"], oil["Quantity"], oil["Notes"]) == (str(exact), Decimal("0.1"), "naïve 🔑")
    assert contents.records["planrecords"][0]["DateCreated"] == "2026-05-04T13:07:09"
    shown = json.loads(show(tmp_path / "a.zip", "--show", "supplyrecords"))
    assert shown[0]["record"]["Quantity"] == 0.1


def test_the_time_of_day_and_nested_days_survive_the_reader() -> None:
    """LiteDB keeps moments in UTC, also those of stock that a visit used."""
    path = data("primary") / "cartracker.db"
    source = read_litedb(path, ZoneInfo("Asia/Jakarta"))
    contents = planned(source)
    oil = contents.records["supplyrecords"][0]
    assert oil["Date"] == "2023-01-08T07:00:00"
    assert oil["RequisitionHistory"][0]["Date"] == "2023-03-11T07:00:00"
    assert source.shifted


@pytest.mark.parametrize("table", ["planrecordtemplates", "inspectionrecordtemplates"])
def test_templates_hold_days_as_text(table: str) -> None:
    """They are forms that somebody saved, so the old server's format is all there is."""
    form = {
        "Id": 1, "VehicleId": 1, "Date": "5/4/2026", "DateCreated": "5/4/2026",
        "Fields": [{"FieldType": "Radio", "ActionItemType": "RepairRecord"}],
    }  # fmt: skip
    source = litedb()
    source.add(table, [sources._plain(form, UTC)])
    (kept,) = planned(source).records[table]
    assert (kept["Date"], kept["DateCreated"]) == ("5/4/2026", "5/4/2026")
    assert kept["Fields"] == [{"FieldType": 2, "ActionItemType": 1}]
    assert source.shifted == 0


@pytest.mark.django_db(transaction=True)
def test_a_postgresql_source_with_templates_can_be_read(legacy_databases: None) -> None:
    """One saved form was once enough to make the whole source unreadable."""
    name = "planrecordtemplates"
    with psycopg.connect(address("legacy_sparse"), autocommit=True) as database:
        database.execute(f"CREATE TABLE app.{name} (id INT, vehicleid INT, data jsonb)")
        try:
            database.execute(f"GRANT SELECT ON app.{name} TO {READER}")
            form = json.dumps({"Id": 1, "DateCreated": "5/4/2026", "Description": "Tyres"})
            database.execute(f"INSERT INTO app.{name} VALUES (1, 1, %s)", [form])
            source = read_postgres(address("legacy_sparse", READER))
        finally:
            database.execute(f"DROP TABLE app.{name}")
    assert planned(source).records[name][0]["DateCreated"] == "5/4/2026"


def test_every_file_is_kept_whether_or_not_a_record_names_it(root: Path) -> None:
    (root / "documents" / "old").mkdir()
    (root / "documents" / "old" / "Rechnung für März\u202f1.txt").write_text("Paid.")
    (root / "images" / "huge.jpg").write_bytes(b"\xff\xd8" + bytes(3 * 2**20))
    contents = planned(root=root)
    assert "files/documents/old/Rechnung für März\u202f1.txt" in contents.files
    assert "files/images/huge.jpg" in contents.files  # Over the upload limit.
    assert len(contents.files) == len(facts("primary")["files"]) + 2


def test_what_cannot_be_looked_at_is_not_passed_over(root: Path, tmp_path: Path) -> None:
    elsewhere = tmp_path / "elsewhere"
    elsewhere.mkdir()
    (elsewhere / "b.txt").write_text("b")
    (root / "images" / "more").symlink_to(elsewhere, target_is_directory=True)
    (root / "images" / "one.txt").symlink_to(elsewhere / "b.txt")
    (root / "images" / "gone.txt").symlink_to(elsewhere / "none.txt")
    closed = root / "documents" / "closed"
    closed.mkdir()
    (closed / "a.txt").write_text("a")
    closed.chmod(0)
    try:
        found = {location: message for message, location in lost(planned(root=root))}
    finally:
        closed.chmod(0o700)
    assert "not followed" in found["/images/more"]
    assert "outside the media directory" in found["/images/one.txt"]
    assert "leads nowhere" in found["/images/gone.txt"]
    assert "directory that cannot be read" in found["/documents/closed"]


def test_a_name_that_could_escape_is_refused(root: Path) -> None:
    (root / "documents" / "..\\evil.txt").write_text("x")
    message = "A file that has a name that no archive can hold."
    assert (message, "/documents/..\\evil.txt") in lost(planned(root=root))


# Mismatches


def test_an_archive_that_is_there_is_compared(made: Path) -> None:
    before = made.read_bytes()
    assert compare(read(made), planned()) == []
    source = litedb()
    change(source, "equipmentrecords", 2, IsEquipped=False)
    number = add(source, "supplyrecords", 1)
    source.documents["inspectionrecords"].clear()
    assert compare(read(made), planned(source)) == [
        f"supplyrecords lacks 1 records: {number}.",
        "equipmentrecords differs in 1 records: 2.",
        "inspectionrecords has too many 1 records: 1.",
    ]
    with pytest.raises(ArchiveError, match="already exists"):
        write(made, planned())
    assert made.read_bytes() == before


def test_changed_files_do_not_match(made: Path, root: Path) -> None:
    receipt, *_ = sorted((root / "documents").iterdir())
    receipt.write_bytes(b"%PDF-1.4 another one")
    (root / "images" / "new.txt").write_text("new")
    next((root / "images").glob("*.svg")).unlink()
    found = compare(read(made), planned(root=root))
    assert f"files/documents/{receipt.name} is another file in the source." in found
    assert "files/images/new.txt is only in the source." in found
    assert any(line.endswith(".svg is only in the archive.") for line in found)
    assert any("The manifest says something else about left_out" in line for line in found)


def test_a_source_that_changes_meanwhile_leaves_no_archive(
    root: Path, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    contents = planned(root=root)
    real = archive.read

    victim = sorted((root / "documents").iterdir())[0]

    def changes_one(*args: Any) -> Contents:
        victim.write_bytes(b"%PDF-1.4 changed")
        return real(*args)

    monkeypatch.setattr(archive, "read", changes_one)
    path = tmp_path / "a.zip"
    with pytest.raises(ArchiveError, match="does not match the source"):
        write(path, contents)
    assert not path.exists()
    assert not list(tmp_path.glob(".legacy-*"))


def rewritten(path: Path, change: Callable[[dict[str, bytes]], None]) -> Path:
    """The same archive with other members, all of them valid for the ZIP format."""
    with zipfile.ZipFile(path) as opened:
        members = {name: opened.read(name) for name in opened.namelist()}
    change(members)
    target = path.with_name("changed.zip")
    with zipfile.ZipFile(target, "w") as opened:
        for name, content in members.items():
            opened.writestr(name, content)
    return target


def says(members: dict[str, bytes], change: Callable[[Any], None]) -> None:
    manifest = json.loads(members["manifest.json"])
    change(manifest)
    members["manifest.json"] = json.dumps(manifest).encode()


def escapes(members: dict[str, bytes]) -> None:
    content = b"#!/bin/sh"
    members["files/../../evil.sh"] = content
    entry = {"bytes": len(content), "sha256": hashlib.sha256(content).hexdigest()}
    says(members, lambda m: m["contents"].update({"files/../../evil.sh": entry}))


SUPPLIES = "records/supplyrecords.json"


@pytest.mark.parametrize(
    ("damage", "message"),
    [
        (lambda m: m.update({SUPPLIES: m[SUPPLIES].replace(b"440000", b"440001")}), "checksum"),
        (lambda m: m.pop(SUPPLIES), "exactly what its manifest lists"),
        (lambda m: m.update({"files/extra.txt": b"?"}), "exactly what its manifest lists"),
        (lambda m: m.pop("manifest.json"), "not a legacy archive"),
        (lambda m: m.update({"manifest.json": b"{"}), "not a legacy archive"),
        (lambda m: says(m, lambda x: x.update(kind="backup")), "not a legacy archive"),
        (lambda m: says(m, lambda x: x.update(format=2)), "Another version of Odometrix"),
        (lambda m: says(m, lambda x: x["contents"].pop(SUPPLIES)), "not a legacy archive"),
        (
            lambda m: says(m, lambda x: x["contents"][SUPPLIES].update(documents=2)),
            "another number of records",
        ),
        (escapes, "not a legacy archive"),
    ],
)
def test_a_changed_archive_is_refused(
    made: Path, tmp_path: Path, damage: Callable[[dict[str, bytes]], None], message: str
) -> None:
    changed = rewritten(made, damage)
    with pytest.raises(CommandError, match=message):
        show(changed, "--extract", str(tmp_path / "out"))
    assert not (tmp_path / "out").exists()  # Nothing is unpacked before all of it is checked.
    assert not list(tmp_path.rglob("evil.sh"))


@pytest.mark.parametrize("part", [0.3, 0.6, 0.99])
def test_a_damaged_archive_is_refused(made: Path, part: float) -> None:
    content = made.read_bytes()
    broken = made.with_name("broken.zip")
    broken.write_bytes(content[: int(len(content) * part)])
    with pytest.raises(CommandError, match="damaged or incomplete"):
        show(broken)
    # A single byte in the contents of a file.
    start = content.index(b"records/gasrecords.json") + 200
    broken.write_bytes(content[:start] + bytes([content[start] ^ 1]) + content[start + 1 :])
    with pytest.raises(CommandError, match=r"damaged|checksum"):
        show(broken)


def test_what_is_no_archive_is_refused(tmp_path: Path) -> None:
    with pytest.raises(CommandError, match="does not exist"):
        show(tmp_path / "none.zip")
    (tmp_path / "text.zip").write_text("no")
    with pytest.raises(CommandError, match="damaged or incomplete"):
        show(tmp_path / "text.zip")
    with pytest.raises(CommandError, match="--vehicle needs --show"):
        show(tmp_path / "text.zip", "--vehicle", "1")


# As part of the comparison


def test_a_mismatch_with_an_existing_archive_is_no_success(
    import_: Import, people: tuple[User, User], tmp_path: Path, root: Path
) -> None:
    import_("litedb", *MAPPED)
    path = tmp_path / "a.zip"
    options = [
        "reconcile_legacy", "--litedb", str(root / "cartracker.db"), "--media", str(root),
        *MAPPED, "--accept-lost-files", "1", "--archive", str(path),
    ]  # fmt: skip
    call_command(*options, stdout=io.StringIO())
    kept = path.read_bytes()
    (root / "documents" / "late.txt").write_text("One more")
    out = io.StringIO()
    with pytest.raises(CommandError, match="Do not switch yet"):
        call_command(*options, stdout=out)
    assert "is of another source or moment. Choose a new name." in out.getvalue()
    assert "files/documents/late.txt is only in the source." in out.getvalue()
    assert path.read_bytes() == kept


def test_an_archive_that_cannot_be_written_is_no_success(
    import_: Import, people: tuple[User, User], tmp_path: Path
) -> None:
    import_("litedb", *MAPPED)
    out = io.StringIO()
    with pytest.raises(CommandError, match="Do not switch yet"):
        call_command(
            "reconcile_legacy", *arguments("litedb", "primary"), *MAPPED, "--accept-lost-files",
            "1", "--archive", str(tmp_path / "nowhere" / "a.zip"), stdout=out,
        )  # fmt: skip
    assert "is not a directory. Nothing was written." in out.getvalue()


def test_an_unknown_table_has_to_be_accepted(
    import_: Import,
    people: tuple[User, User],
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    import_("litedb", *MAPPED)

    def newer(*args: Any) -> Source:
        source = read_litedb(*args)
        source.unknown.append("tirerecords")
        return source

    monkeypatch.setattr("apps.legacy.command.read_litedb", newer)
    options = [
        "reconcile_legacy", *arguments("litedb", "primary"), *MAPPED, "--accept-lost-files", "1",
        "--archive", str(tmp_path / "a.zip"), "--json",
    ]  # fmt: skip
    out = io.StringIO()
    with pytest.raises(CommandError, match=r"Do not switch yet\. 1 thing is left"):
        call_command(*options, stdout=out)
    (problem,) = json.loads(out.getvalue())["problems"]
    assert "--without-table tirerecords" in problem["message"]
    call_command(*options, "--without-table", "tirerecords", stdout=io.StringIO())


def test_a_day_without_a_date_is_null() -> None:
    source = litedb()
    change(source, "supplyrecords", 1, Date=None)
    change(source, "equipmentrecords", 1, Bought=date(2020, 2, 29), Raw=b"\x01\x02")
    contents = planned(source)
    assert contents.records["supplyrecords"][0]["Date"] is None
    box = contents.records["equipmentrecords"][0]
    assert (box["Bought"], box["Raw"]) == ("2020-02-29", "0102")
