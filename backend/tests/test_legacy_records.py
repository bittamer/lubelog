"""An import brings every record, receipt and photo into History once, or changes nothing at all."""

import hashlib
import io
import json
import shutil
from collections import Counter
from collections.abc import Callable
from datetime import UTC, date, timedelta
from decimal import Decimal
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

import pytest
from django.core.files.storage import default_storage
from django.core.management import CommandError, call_command
from django.db import OperationalError
from django.db.models import Sum
from PIL import Image

from apps.accounts.models import User
from apps.attachments import services
from apps.attachments.models import Attachment
from apps.attachments.services import remove_attachment
from apps.garages.models import Garage
from apps.garages.services import ensure_personal_garage
from apps.legacy import importing
from apps.legacy.media import Media
from apps.legacy.models import ImportedVehicle
from apps.legacy.preview import ChoiceError, Choices, build
from apps.legacy.records import Entry, convert_record
from apps.legacy.rules import destination
from apps.legacy.sources import Source, read_litedb
from apps.records.corrections import change_record
from apps.records.distance import DistanceProblem, vehicle_distance
from apps.records.models import MeterChange, Record, RecordType, WorkItem
from apps.vehicles.models import Vehicle, VehicleClass
from apps.vehicles.services import remove_photo

from .conftest import PASSWORD, Browser
from .legacy_sources import KINDS, MAPPED, MAPPED_SPARSE, READER, address, arguments, data, facts

Import = Callable[..., Any]
Bring = Callable[..., importing.Import]
PHOTO = facts("primary")["vehicles"][0]["id"]
TABLES = {
    "gasrecords": {RecordType.FUEL, RecordType.CHARGING},
    "servicerecords": {RecordType.MAINTENANCE},
    "collisionrecords": {RecordType.MAINTENANCE},
    "upgraderecords": {RecordType.MAINTENANCE},
    "taxrecords": {RecordType.EXPENSE},
    "odometerrecords": {RecordType.READING},
    "notes": {RecordType.NOTE},
}
CATEGORY = {"servicerecords": "service", "collisionrecords": "repair", "upgraderecords": "upgrade"}


@pytest.fixture
def import_(legacy_databases: None, monkeypatch: pytest.MonkeyPatch) -> Import:
    """Run the command as an operator does and return its report."""

    def command(kind: str, *options: str, source: str = "primary", text: bool = False) -> Any:
        monkeypatch.setenv("ODX_LEGACY_DATABASE", address(f"legacy_{source}", READER))
        out = io.StringIO()
        form = [] if text else ["--json"]
        call_command("import_legacy", *arguments(kind, source), *form, *options, stdout=out)
        return out.getvalue() if text else json.loads(out.getvalue())

    return command


@pytest.fixture
def files(tmp_path: Path) -> Path:
    """A copy of the legacy media that a test may change, with a photo in place of the SVG."""
    root = tmp_path / "legacy"
    shutil.copytree(data("primary"), root, ignore=shutil.ignore_patterns("*.db"))
    (picture,) = (root / "images").iterdir()
    photo = Image.new("RGB", (900, 600), "orangered")
    exif = Image.Exif()
    exif[0x010E] = "taken at home"
    photo.save(picture, "JPEG", exif=exif)
    return root


@pytest.fixture
def bring(people: tuple[User, User], files: Path) -> Bring:
    def run(source: Source | None = None, **changes: Any) -> importing.Import:
        return importing.run(
            source or litedb(), Media(files, 2**20), Choices(**(CHOICES | changes))
        )

    return run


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


def problems(caught: "pytest.ExceptionInfo[importing.Unresolved]") -> list[str]:
    return [problem.code for problem in caught.value.preview.problems]


def snapshot() -> list[Any]:
    """Everything a second import could disturb."""
    return [
        list(model._default_manager.order_by("pk").values())
        for model in (Vehicle, Record, WorkItem, Attachment, ImportedVehicle, Garage)
    ]


def shown(installation: str) -> list[Any]:
    """What History holds, without the ids that differ from one import to the next."""
    names = (
        "vehicle__name", "record_type", "occurred_at", "description", "notes", "total_amount",
        "currency", "author__username", "reading__entered_value", "reading__entered_unit",
        "reading__meter_change", "reading__meter_end_value", "maintenance__category",
        "maintenance__tags", "fuel__volume", "fuel__unit", "fuel__unit_price", "fuel__fill",
        "fuel__missed", "charging__energy_kwh", "charging__battery_start", "charging__battery_end",
        "charging__location", "expense__category", "expense__label", "note__tags",
    )  # fmt: skip
    rows = Record.objects.filter(vehicle__legacy_origin__installation=installation)
    # A note has no date of its own, so it carries the moment of its import.
    return sorted(
        (
            {
                n: str(v)
                for n, v in row.items()
                if (n, row["record_type"]) != ("occurred_at", "note")
            }
            for row in rows.values(*names)
        ),
        key=str,
    )


def sign_in(browser: Browser, name: str) -> Browser:
    user = User.objects.get(username=name)
    user.set_password(PASSWORD)
    user.save()
    assert browser.login(name).status_code == 200
    return browser


# Reconciliation with what the source holds


@pytest.mark.parametrize("kind", KINDS)
def test_every_record_arrives_with_its_day_and_total(
    import_: Import, people: tuple[User, User], kind: str
) -> None:
    report = import_(kind, *MAPPED)
    for expected in facts("primary")["vehicles"]:
        records = legacy(expected["id"]).records
        for table, types in TABLES.items():
            found = records.filter(record_type__in=types)
            if table in CATEGORY:
                found = found.filter(maintenance__category=CATEGORY[table])
            assert found.count() == expected["records"][table], (expected["name"], table)
            if table in expected["cost"]:
                total = found.aggregate(total=Sum("total_amount"))["total"] or 0
                assert total == Decimal(expected["cost"][table]), (expected["name"], table)
        energy = "charging__energy_kwh" if expected["energy"]["unit"] == "kWh" else "fuel__volume"
        quantity = records.aggregate(total=Sum(energy))["total"]
        assert quantity == Decimal(expected["energy"]["quantity"])
        # The last days of the Avanza and the XSR hold a finished plan and a reading.
        dated = records.exclude(record_type="note").order_by("occurred_at")
        assert str(dated[0].occurred_at.date()) == expected["first_date"]
        (reconciled,) = [v for v in report["imported"] if v["id"] == expected["id"]]
        assert sum(n["added"] for n in reconciled["records"].values()) == records.count()
        assert all(n["source"] == n["added"] for n in reconciled["records"].values())
    assert set(Record.objects.exclude(currency="").values_list("currency", flat=True)) == {"IDR"}
    assert all(Garage.objects.values_list("currency_locked", flat=True))
    assert report["not_imported"] == {
        "reminder": 6, "planned_work": 2, "archive": 5, "files": 2,
    }  # fmt: skip


def test_both_databases_give_the_same_history(import_: Import, people: tuple[User, User]) -> None:
    for kind in KINDS:
        import_(kind, *MAPPED, "--installation", kind)
    first, second = map(shown, KINDS)
    assert len(first) == sum(
        sum(v["records"][table] for table in TABLES) for v in facts("primary")["vehicles"]
    )
    assert first == second


@pytest.mark.parametrize("kind", KINDS)
def test_a_sparse_history_invents_nothing(
    import_: Import, people: tuple[User, User], kind: str
) -> None:
    """Two services a year without a cost or reading. No unit or currency has to be named."""
    import_(kind, *MAPPED_SPARSE, source="sparse")
    visits = Record.objects.order_by("occurred_at")
    assert [str(visit.occurred_at.date()) for visit in visits] == [
        f"{year}-0{month}-12" for year in (2023, 2024, 2025) for month in (2, 8)
    ]
    assert {(v.description, v.total_amount, v.currency) for v in visits} == {
        ("Servis rutin", None, "")
    }
    assert not visits.exclude(reading=None).exists()
    assert not Garage.objects.filter(currency_locked=True).exists()


# Meters


@pytest.mark.parametrize("kind", KINDS)
def test_a_replaced_meter_shows_its_own_readings_and_the_whole_distance(
    import_: Import, people: tuple[User, User], browser: Browser, kind: str
) -> None:
    report = import_(kind, *MAPPED)
    source = litedb().documents
    difference = int(source["vehicles"][1]["OdometerDifference"])
    stored = [
        record["Mileage"]
        for table in ("odometerrecords", "gasrecords", "servicerecords")
        for record in source[table]
        if record["VehicleId"] == 2
    ]
    xsr = legacy(2)
    path = f"garages/{xsr.garage_id}/vehicles/{xsr.pk}/distance/"
    distance = sign_in(browser, "sari").get(path).json()
    # LubeLogger's stored readings are the distance since the first meter was new.
    assert Decimal(distance["distance_km"]) == max(stored)
    assert distance["complete"]
    assert report["imported"][1]["distance_km"] == f"{max(stored)}.0"

    readings = xsr.records.exclude(reading=None).select_related("reading")
    (change,) = readings.filter(reading__meter_change=MeterChange.REPLACEMENT)
    assert change.record_type == RecordType.READING
    assert change.reading.entered_value == 0
    assert change.reading.meter_end_value == difference
    assert change.occurred_at.date() == date(2024, 5, 18)
    # Its owner wrote down what the new meter showed.
    for note in readings.filter(notes__startswith="The meter shows"):
        assert f"The meter shows {note.reading.entered_value.normalize():f}." == note.notes
    assert readings.filter(notes__startswith="The meter shows").count() == 2
    latest = readings.order_by("occurred_at").last()
    assert latest is not None
    assert latest.reading.entered_value == max(stored) - difference


def test_an_unexplained_drop_is_marked_and_not_guessed(bring: Bring) -> None:
    result = bring()
    finding = [f for f in result.preview.findings if f.code == "reading_falls"]
    assert finding
    distance = vehicle_distance(legacy(5))
    assert not distance.complete
    found = [r for r in distance.readings if r.problem is not DistanceProblem.NONE]
    assert [r.problem for r in found] == [DistanceProblem.UNEXPLAINED_DROP]
    assert found[0].reading.at.date() == date(2021, 8, 22)


def test_the_day_of_a_replacement_explains_a_drop(bring: Bring) -> None:
    """LubeLogger knew nothing of it, so where the old meter stopped stays unknown."""
    result = bring(replaced=CHOICES["replaced"] | {5: date(2021, 8, 21)})
    assert not [f for f in result.preview.findings if f.code == "reading_falls"]
    (change,) = legacy(5).records.filter(reading__meter_change=MeterChange.REPLACEMENT)
    assert change.reading.meter_end_value is None
    problems = {r.problem for r in vehicle_distance(legacy(5)).readings}
    assert problems == {DistanceProblem.NONE, DistanceProblem.END_UNKNOWN}


def test_an_adjusted_meter_needs_a_day_or_stays_as_stored(bring: Bring) -> None:
    with pytest.raises(importing.Unresolved) as caught:
        bring(replaced={})
    assert problems(caught) == ["meter_date"]
    with pytest.raises(importing.Unresolved) as caught:
        bring(replaced={2: date(2022, 3, 1)})
    assert problems(caught) == ["meter_date"]
    assert "cannot have been replaced on 2022-03-01" in caught.value.preview.problems[0].message
    assert not Vehicle.objects.exists()
    result = bring(replaced={2: None})
    assert not Record.objects.filter(reading__meter_change=MeterChange.REPLACEMENT).exists()
    assert "adjusted_reading" in {f.code for f in result.preview.findings}
    assert vehicle_distance(legacy(2)).complete


def test_readings_that_were_multiplied_stay_as_stored(bring: Bring) -> None:
    source = litedb()
    source.documents["vehicles"][1]["OdometerMultiplier"] = "1.05"
    with pytest.raises(ChoiceError, match="multiplied the readings of vehicle 2"):
        bring(source)
    bring(source, replaced={})
    assert vehicle_distance(legacy(2)).complete


# Visits, payments and energy


@pytest.mark.parametrize("kind", KINDS)
def test_an_itemized_invoice_counts_once(
    import_: Import, people: tuple[User, User], browser: Browser, kind: str
) -> None:
    import_(kind, *MAPPED)
    avanza = legacy(1)
    path = f"garages/{avanza.garage_id}/records/?vehicle_id={avanza.pk}"
    records = sign_in(browser, "sari").get(path).json()["records"]
    (invoice,) = [r for r in records if r["description"] == "Servis 30.000 km"]
    assert Decimal(invoice["total_amount"]) == 1_240_000
    assert invoice["maintenance"]["category"] == "service"
    assert invoice["maintenance"]["tags"] == ["dealer"]
    assert [(i["description"], i["amount"]) for i in invoice["maintenance"]["items"]] == [
        ("Oli mesin", "440000.000"), ("Filter oli", "65000.000"),
        ("Kampas rem", "485000.000"), ("Jasa", "250000.000"),
    ]  # fmt: skip
    assert invoice["notes"].startswith("- Oli mesin 440.000\n")
    # Neither the items nor the oil taken from stock count again.
    spent = sum(Decimal(r["total_amount"]) for r in records if r["total_amount"])
    assert spent == sum(map(Decimal, facts("primary")["vehicles"][0]["cost"].values()))
    query = f"vehicle_id={avanza.pk}&period=custom&start=2023-03-11&end=2023-03-11&time_zone=UTC"
    stats = browser.get(f"garages/{avanza.garage_id}/analytics/maintenance/?{query}").json()
    assert (stats["visits"], stats["total"]) == (1, "1240000.000")


def test_payments_and_energy_keep_their_meaning(bring: Bring) -> None:
    bring()
    expenses = Record.objects.filter(record_type="expense")
    kinds = Counter(expenses.values_list("expense__category", "expense__label"))
    assert kinds == {
        ("registration_tax", "Pajak tahunan"): 18,
        ("insurance", ""): 5,
        ("registration_tax", "Toll, holiday trip"): 1,
    }
    scenarios = facts("primary")["scenarios"]
    fuel = Record.objects.filter(record_type="fuel")
    assert fuel.filter(fuel__fill="partial").count() == len(scenarios["partial-fill"]["gasrecords"])
    assert fuel.filter(fuel__missed=True).count() == len(scenarios["missed-fill"]["gasrecords"])
    assert fuel.filter(reading=None).count() == len(scenarios["missing-reading"]["gasrecords"])
    assert not fuel.exclude(fuel__unit="litre").exists()
    charging = Record.objects.filter(record_type="charging")
    unknown = charging.filter(total_amount=None)
    assert unknown.count() == len(scenarios["unknown-cost"]["gasrecords"])
    assert set(unknown.values_list("charging__location", flat=True)) == {"home"}
    assert legacy(2).records.get(description="Touring screen").total_amount == Decimal("675000.5")


def test_units_stay_what_they_were(bring: Bring) -> None:
    bring(distance_unit="mi", fuel_unit="gallon")
    first = legacy(1).records.exclude(reading=None).earliest("occurred_at")
    (raw,) = [r for r in litedb().documents["gasrecords"] if r["Id"] == 1]
    assert (first.reading.entered_value, first.reading.entered_unit) == (raw["Mileage"], "mi")
    assert first.reading.odometer_km == round(raw["Mileage"] * Decimal("1.609344"), 1)
    assert (first.fuel.volume, first.fuel.unit) == (Decimal(str(raw["Gallons"])), "gallon")


@pytest.mark.parametrize("kind", KINDS)
def test_days_begin_where_the_old_server_was(
    import_: Import, people: tuple[User, User], kind: str
) -> None:
    """The fixtures hold midnight in UTC, so for LiteDB another zone would move the days."""
    zone = "Asia/Jakarta" if kind == "postgresql" else "UTC"
    import_(kind, *MAPPED, "--time-zone", zone)
    tax = legacy(1).records.filter(expense__category="insurance").earliest("occurred_at")
    local = tax.occurred_at.astimezone(ZoneInfo(zone))
    assert (local.date(), local.hour) == (date(2021, 4, 1), 12)


def test_notes_keep_title_and_text(bring: Bring) -> None:
    bring()
    note = legacy(1).records.get(record_type="note")
    assert note.notes == "Tyre pressure\n\nFront 33 psi\nRear 33 psi"
    assert legacy(3).records.get(record_type="note").notes.endswith("🔑 “kecil”")
    assert note.occurred_at - legacy(1).created_at < timedelta(minutes=5)


# Authors and other people


def test_authors_are_known_or_stay_unknown(
    bring: Bring, new_browser: Callable[[], Browser]
) -> None:
    """The Avanza was open to two people, so nobody can say whose its records were."""
    bring(vehicles={1: "sari", 2: "budi"})
    sari = User.objects.get(username="sari")
    for number, author in ((1, None), (2, sari.pk), (4, sari.pk)):
        vehicle = legacy(number)
        assert set(vehicle.records.values_list("author_id", flat=True)) == {author}
        assert {f.author_id for f in vehicle.attachments.all()} <= {author}
    browser = sign_in(new_browser(), "sari")
    records = browser.get(f"garages/{legacy(1).garage_id}/records/").json()["records"]
    assert {r["author_id"] for r in records if r["vehicle_id"] == str(legacy(1).pk)} == {None}


def test_an_imported_record_can_be_corrected(bring: Bring) -> None:
    bring()
    avanza = legacy(1)
    note = avanza.records.get(record_type="note")
    changed = change_record(
        avanza.garage, User.objects.get(username="sari"), note.pk, 1,
        {"note": {"client_id": note.client_id, "vehicle_id": avanza.pk, "notes": "33 psi",
                  "occurred_at": note.occurred_at, "note": {"tags": [], "related_id": None}}},
    )  # fmt: skip
    assert (changed.version, changed.author) == (2, None)


def test_devices_learn_about_all_of_it(bring: Bring, browser: Browser) -> None:
    bring()
    sign_in(browser, "budi")
    garage = legacy(3).garage
    cursor, records, attached = "", set(), []
    while True:
        page = browser.get(f"garages/{garage.pk}/changes/?limit=200{cursor}").json()
        records |= {r["client_id"] for r in page["records"]}
        attached += page["files"]["attachments"]
        cursor = f"&cursor={page['cursor']}"
        if not page["more"]:
            break
    assert len(records) == garage.records.count() == 66
    assert [file["name"] for file in attached] == ["Fuel receipt 12.pdf"]


# Files


@pytest.mark.parametrize("kind", KINDS)
def test_receipts_are_the_original_files(
    import_: Import, people: tuple[User, User], new_browser: Callable[[], Browser], kind: str
) -> None:
    report = import_(kind, *MAPPED)
    known = facts("primary")
    assert Attachment.objects.count() == 6
    names: Counter[str] = Counter()
    sari, budi = sign_in(new_browser(), "sari"), sign_in(new_browser(), "budi")
    for file in Attachment.objects.select_related("garage"):
        path = f"garages/{file.garage_id}/attachments/{file.client_id}/content/"
        mine = file.garage == people[0].personal_garage
        owner, other = (sari, budi) if mine else (budi, sari)
        content = b"".join(owner.get(path).streaming_content)
        assert other.get(path).status_code == 404
        assert hashlib.sha256(content).hexdigest() == file.upload_sha256
        assert file.upload_sha256 in known["files"].values()
        names[file.name] += 1
    assert names == {"Fuel receipt 12.pdf": 4, "Invoice 30000 km.pdf": 1, "Bumper estimate.pdf": 1}
    invoice = Attachment.objects.get(name="Invoice 30000 km.pdf")
    assert invoice.record is not None and invoice.record.description == "Servis 30.000 km"
    (missing,) = [p for p in report["files"]["problems"] if p["state"] == "missing"]
    assert [missing["location"]] == known["missing_files"]
    assert (missing["table"], missing["record"]) == ("servicerecords", 16)
    # Records that name one file get one copy each, so removing one leaves the others.
    assert len({file.file.name for file in Attachment.objects.all()}) == 6


def test_a_photo_arrives_once_without_its_metadata(bring: Bring, browser: Browser) -> None:
    result = bring()
    assert [plan.id for plan in result.preview.vehicles if plan.photo] == [PHOTO]
    avanza = legacy(1)
    sign_in(browser, "sari")
    answer = browser.get(f"garages/{avanza.garage_id}/vehicles/{avanza.pk}/photo/")
    with Image.open(io.BytesIO(b"".join(answer.streaming_content))) as photo:
        assert photo.format == "JPEG"
        assert not photo.getexif()
    remove_photo(avanza, actor=User.objects.get(username="sari"))
    bring()
    assert not legacy(1).photo


def test_a_photo_of_its_owner_is_not_replaced(bring: Bring) -> None:
    bring()
    avanza = legacy(1)
    ImportedVehicle.objects.filter(pk=avanza.pk).update(photo_sha256="")
    before = avanza.photo.name
    bring()
    assert legacy(1).photo.name == before


def test_a_file_that_turns_up_later_is_added(bring: Bring, files: Path) -> None:
    bring()
    before = snapshot()[1]
    lost = files / facts("primary")["missing_files"][0].lstrip("/")
    lost.write_bytes(b"%PDF-1.4 found again")
    bring()
    (added,) = Attachment.objects.filter(
        upload_sha256=hashlib.sha256(lost.read_bytes()).hexdigest()
    )
    assert added.record is not None and added.record.description == "Oil change"
    assert snapshot()[1] == before
    bring()
    assert Attachment.objects.count() == 7


def test_a_photo_that_breaks_off_is_reported(bring: Bring, files: Path) -> None:
    (picture,) = (files / "images").iterdir()
    noise = Image.effect_noise((900, 600), 90).convert("RGB")
    noise.save(picture, "JPEG")
    picture.write_bytes(picture.read_bytes()[:3000])
    result = bring()
    assert [(p.table, p.state) for p in result.preview.file_problems if p.table == "vehicles"] == [
        ("vehicles", "unsupported")
    ]
    assert not legacy(1).photo
    assert Record.objects.count()


# Once


@pytest.mark.parametrize("kinds", [KINDS, KINDS[::-1]])
def test_repeating_it_changes_nothing(
    import_: Import, people: tuple[User, User], kinds: tuple[str, str]
) -> None:
    import_(kinds[0], *MAPPED)
    before = snapshot()
    stored = sorted(default_storage.listdir(f"garages/{legacy(1).garage_id}/attachments")[1])
    report = import_(kinds[1], *MAPPED)
    assert snapshot() == before
    assert not any(n["added"] for v in report["imported"] for n in v["records"].values())
    assert not any(v["files_added"] or v["photo_added"] for v in report["imported"])
    assert stored == sorted(
        default_storage.listdir(f"garages/{legacy(1).garage_id}/attachments")[1]
    )


def test_what_an_owner_changed_or_removed_stays_so(bring: Bring) -> None:
    bring()
    sari, avanza = User.objects.get(username="sari"), legacy(1)
    removed = avanza.records.get(description="Dash camera")
    change_record(avanza.garage, sari, removed.pk, 1, None)
    file = Attachment.objects.get(name="Bumper estimate.pdf")
    remove_attachment(avanza.garage, actor=sari, client_id=file.client_id)
    Record.objects.filter(description="Rear bumper repaint").update(total_amount=1, version=2)
    before = snapshot()
    result = bring()
    assert snapshot() == before
    assert result.preview.vehicles[0].removed == {"maintenance": 1}
    assert not avanza.records.filter(description="Dash camera", deleted_at=None).exists()


def test_vehicles_imported_before_get_their_records(bring: Bring) -> None:
    """The first version of this import brought vehicles alone, one of them archived."""
    bring()
    Attachment.objects.all().delete()
    Record.objects.all().delete()
    ImportedVehicle.objects.update(photo_sha256="")
    Vehicle.objects.update(photo="")
    vehicles = list(Vehicle.objects.order_by("pk").values("pk", "archived_at", "name"))
    result = bring(classes={}, purchased={})
    assert not result.added
    assert Record.objects.count() == sum(
        sum(v["records"][table] for table in TABLES) for v in facts("primary")["vehicles"]
    )
    assert Attachment.objects.count() == 6
    assert legacy(1).photo
    assert list(Vehicle.objects.order_by("pk").values("pk", "archived_at", "name")) == vehicles


def test_a_changed_powertrain_stops_records_it_cannot_have(bring: Bring) -> None:
    bring()
    Record.objects.filter(vehicle=legacy(4)).delete()
    Vehicle.objects.filter(pk=legacy(4).pk).update(powertrain="combustion")
    before = snapshot()
    with pytest.raises(importing.Unresolved) as caught:
        bring()
    assert problems(caught) == ["other_powertrain"]
    assert snapshot() == before


# All or nothing


@pytest.mark.parametrize(
    ("changes", "codes"),
    [
        ({"currency": None}, ["no_currency"]),
        ({"currency": "USD"}, ["other_currency", "other_currency"]),
        ({"distance_unit": None}, ["no_distance_unit"]),
        ({"fuel_unit": None}, ["no_fuel_unit"]),
    ],
)
def test_units_and_currency_are_never_guessed(
    bring: Bring, media: Path, changes: dict[str, Any], codes: list[str]
) -> None:
    with pytest.raises(importing.Unresolved) as caught:
        bring(**changes)
    assert problems(caught) == codes
    assert not Vehicle.objects.exists()
    assert not media.exists()


def stored_files(media: Path) -> list[Path]:
    return [path for path in media.rglob("*") if path.is_file()]


@pytest.mark.parametrize("step", ["_save_records", "_save_files", "_verify_files"])
def test_a_failure_leaves_neither_rows_nor_files(
    bring: Bring, media: Path, monkeypatch: pytest.MonkeyPatch, step: str
) -> None:
    real, calls = getattr(importing, step), []

    def fails_at_the_third(*args: Any) -> None:
        calls.append(1)
        if len(calls) == 3:
            assert stored_files(media)
            raise RuntimeError("the power went out")
        real(*args)

    monkeypatch.setattr(importing, step, fails_at_the_third)
    with pytest.raises(RuntimeError):
        bring()
    assert not any(snapshot()[:5])
    assert not stored_files(media)
    monkeypatch.undo()
    bring()
    assert len(stored_files(media)) == 7


def test_files_survive_if_nobody_can_tell_whether_rows_name_them(
    bring: Bring, media: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """The connection was lost, perhaps after the commit. Deleting could lose a receipt."""

    def fails(*args: Any, **options: Any) -> None:
        raise OperationalError("the connection is gone")

    monkeypatch.setattr(importing, "_bring", fails)
    monkeypatch.setattr(Attachment.objects, "filter", fails)
    with pytest.raises(OperationalError):
        bring()
    assert len(stored_files(media)) == 7


def test_a_record_stored_differently_takes_everything_back(
    bring: Bring, media: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    real = importing._save_records

    def loses_an_amount(vehicle: Vehicle, rows: Any) -> None:
        real(vehicle, rows)
        Record.objects.filter(description="Dash camera").update(total_amount=1)

    monkeypatch.setattr(importing, "_save_records", loses_an_amount)
    with pytest.raises(importing.ImportFailed, match="upgraderecords was not stored as planned"):
        bring()
    assert not Record.objects.exists()
    assert not stored_files(media)


def test_a_full_disk_stops_it_before_the_first_row(
    bring: Bring, media: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    real, calls = services.store, []

    def fills_up(*args: Any) -> None:
        calls.append(1)
        if len(calls) == 4:
            raise OSError(28, "No space left on device")
        real(*args)

    monkeypatch.setattr(importing, "store", fills_up)
    with pytest.raises(importing.ImportFailed, match="No space left on device"):
        bring()
    assert not Vehicle.objects.exists()
    assert not stored_files(media)


def test_the_command_says_what_went_wrong(
    import_: Import, people: tuple[User, User], monkeypatch: pytest.MonkeyPatch
) -> None:
    def fails(*args: Any) -> None:
        raise importing.ImportFailed("A file could not be stored.")

    monkeypatch.setattr(importing, "_bring", fails)
    with pytest.raises(CommandError, match=r"could not be stored\. Nothing was imported\."):
        import_("litedb", *MAPPED)


def test_other_garages_stay_as_they_are(bring: Bring, owner: User) -> None:
    other = ensure_personal_garage(owner)
    before = Garage.objects.filter(pk=other.pk).values().get()
    bring()
    assert Garage.objects.filter(pk=other.pk).values().get() == before
    assert not other.records.exists() and not other.attachments.exists()
    for garage in Garage.objects.exclude(pk=other.pk):
        assert not garage.records.exclude(vehicle__garage=garage).exists()
        assert not garage.attachments.exclude(record__garage=garage).exists()


def test_the_report_adds_up(import_: Import, people: tuple[User, User]) -> None:
    text = import_("postgresql", *MAPPED, text=True)
    assert "Added: fill-ups 115, maintenance records 12, expenses 11, readings 63, notes 1" in text
    assert "Not imported\n  Records: reminders 6, planned work 2, archive only 5. Files: 2." in text
    assert "is missing" in text
    assert "Imported: vehicles 5, records 548, files 6, photos 0." in text
    for private in ("1240000", "1.240.000", "Front 33 psi", "synthetic-"):
        assert private not in text
    again = import_("litedb", *MAPPED, text=True)
    assert "Imported before: 202" in again
    assert "Imported: vehicles 0, records 0, files 0, photos 0." in again


# Single conversions


def convert(
    table: str, *, electric: bool = False, hours: bool = False, **changes: Any
) -> tuple[Entry | None, set[str]]:
    record = {"Id": 7, "VehicleId": 1, "Date": date(2024, 1, 2), "Notes": "", "Files": []} | changes
    codes: set[str] = set()
    target = destination(table, record, {"IsElectric": electric})
    entry = convert_record(
        table, record, target, hours=hours, note=lambda code, _: codes.add(code)
    )  # fmt: skip
    return entry, codes


@pytest.mark.parametrize(
    ("notes", "total", "items"),
    [
        ("- Oil 40.50\n- Labour 1,200.00", "1240.5", [("Oil", "40.5"), ("Labour", "1200")]),
        ("* Oil: 440.000\n* Jasa = 800.000", "1240000", [("Oil", "440000"), ("Jasa", "800000")]),
        ("- Oil 40\n- Checked the lights", "40", [("Oil", "40"), ("Checked the lights", None)]),
        ("- Oil 40\n- Labour 50", "100", []),  # Something is missing, so nothing is certain.
        ("- Tyre pressure 33\n- Next at 40.000", "1240000", []),
        ("Oil 40\nLabour 60", "100", []),  # No list.
        ("- Oil 40", "0", []),
    ],
)
def test_items_have_to_add_up(notes: str, total: str, items: list[tuple[str, str | None]]) -> None:
    entry, _ = convert(
        "servicerecords", Description="Visit", Mileage=5, Cost=Decimal(total), Notes=notes
    )
    assert entry is not None and entry.notes == notes
    assert entry.items == [(what, None if n is None else Decimal(n)) for what, n in items]


@pytest.mark.parametrize(
    ("table", "changes", "codes"),
    [
        ("servicerecords", {"Date": None}, {"no_date"}),
        ("odometerrecords", {"Mileage": -1}, {"below_zero"}),
        ("odometerrecords", {"Mileage": 10**8}, {"too_much"}),
        ("odometerrecords", {"Mileage": 5, "hours": True}, {"engine_hours"}),
        ("taxrecords", {"Cost": Decimal(-5), "Description": "Refund"}, {"below_zero"}),
        ("taxrecords", {"Cost": Decimal("1e20"), "Description": "Tax"}, {"too_much"}),
        ("taxrecords", {"Cost": Decimal("-Infinity"), "Description": "Tax"}, {"too_much"}),
        ("taxrecords", {"Cost": "a lot", "Description": "Tax"}, {"too_much"}),
        ("odometerrecords", {"Mileage": Decimal("NaN")}, {"too_much"}),
    ],
)
def test_what_history_cannot_hold_goes_to_the_archive(
    table: str, changes: dict[str, Any], codes: set[str]
) -> None:
    entry, noted = convert(table, **changes)
    assert entry is None
    assert noted == codes


def test_unknown_values_stay_unknown() -> None:
    entry, codes = convert(
        "gasrecords", Mileage=0, Gallons=Decimal(0), Cost=Decimal(0), IsFillToFull=True
    )
    assert entry is not None
    assert (entry.shown, entry.total, entry.detail["volume"]) == (None, None, None)
    assert codes == {"no_reading", "no_cost", "no_quantity"}
    entry, codes = convert(
        "gasrecords", electric=True, Mileage=5, Gallons=Decimal("7.1"), Cost=Decimal(9),
        StartingSoc=20, EndingSoc=80, Tags=["Home", "public"],
    )  # fmt: skip
    assert entry is not None
    assert entry.detail == {
        "energy_kwh": Decimal("7.1"), "battery_start": None, "battery_end": None,
        "location": "other",
    }  # fmt: skip
    assert codes == {"default_levels", "no_location"}


def test_long_texts_are_kept_whole_in_the_notes() -> None:
    entry, codes = convert(
        "upgraderecords", Mileage=5, Cost=Decimal("1.23456"), Description="x" * 201,
        Notes="Second line\0", Tags=["t" * 101, "t" * 101, " "],
    )  # fmt: skip
    assert entry is not None
    assert entry.description == "x" * 199 + "…"
    assert entry.notes == "x" * 201 + "\n\nSecond line"
    assert entry.detail["tags"] == ["t" * 99 + "…"]
    assert entry.total == Decimal("1.235")
    assert codes == {"too_long", "too_long_tag", "rounded"}


def test_readings_order_what_happened_within_a_day(bring: Bring) -> None:
    source = litedb("sparse")
    service = source.documents["servicerecords"][0]
    source.documents["servicerecords"] = [
        service | {"Id": n, "Mileage": km, "Cost": Decimal(0), "Description": str(km)}
        for n, km in enumerate((300, 0, 100, 200), start=1)
    ]
    bring(source, people={"rina": "sari"}, vehicles={}, purchased={}, replaced={}, currency=None,
          classes={1: VehicleClass.MOTORCYCLE})  # fmt: skip
    ordered = Record.objects.order_by("occurred_at").values_list("description", flat=True)
    assert list(ordered) == ["100", "200", "300", "0"]


def test_a_preview_counts_what_an_import_would_add(people: tuple[User, User], files: Path) -> None:
    preview = build(litedb(), Media(files, 2**20), Choices(**CHOICES))
    assert preview.ready
    assert sum(len(plan.pending) for plan in preview.vehicles) == 548
    assert sum(len(plan.files) for plan in preview.vehicles) == 6
    assert not Record.objects.exists()
