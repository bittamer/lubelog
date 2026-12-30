"""The final comparison accounts for every record and figure, or says that something is lost."""

import io
import json
import re
from collections.abc import Callable
from datetime import date
from decimal import Decimal
from pathlib import Path
from typing import Any

import pytest
from django.core.files.base import ContentFile
from django.core.files.storage import default_storage
from django.core.management import CommandError, call_command
from django.db import connection

from apps.accounts.models import User
from apps.analytics.fuel_view import garage_fuel
from apps.attachments.services import remove_attachment
from apps.care.models import Reminder, Schedule
from apps.care.services import complete_reminder, delete_reminder
from apps.legacy import importing, reconcile, verdict
from apps.legacy.figures import Average, average, figures
from apps.legacy.media import Media
from apps.legacy.preview import Choices
from apps.legacy.reconcile import Check, FilePlace, Kind, Reconciliation, Status, VehicleResult
from apps.legacy.sources import Source
from apps.records.corrections import change_record
from apps.records.distance import vehicle_distance
from apps.records.models import ReadingDetail, Record
from apps.vehicles.models import Powertrain, Vehicle
from apps.vehicles.services import remove_photo, update_vehicle

from .legacy_sources import (
    CHOICES,
    KINDS,
    LEGACY,
    MAPPED,
    MAPPED_SPARSE,
    READER,
    Bring,
    Import,
    address,
    arguments,
    data,
    facts,
    files_of,
    legacy,
    litedb,
    lubelogger,
    rows_of,
)
from .test_legacy_fixtures import generator

Reconcile = Callable[..., tuple[Any, str]]
Compare = Callable[..., Reconciliation]
AVANZA, XSR, VARIO, ELECTRIC, ERTIGA = range(1, 6)
LOST = ("--accept-lost-files", "1")  # The receipt that LubeLogger lost itself.


@pytest.fixture
def reconcile_(
    legacy_databases: None, monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> Reconcile:
    """Run the command as an operator does. Returns its report and why it failed, if it did."""

    def command(
        kind: str, *options: str, source: str = "primary", text: bool = False, name: str = ""
    ) -> tuple[Any, str]:
        monkeypatch.setenv("ODX_LEGACY_DATABASE", address(f"legacy_{source}", READER))
        out, failure = io.StringIO(), ""
        form = [] if text else ["--json"]
        path = tmp_path / f"{name or kind}.zip"
        try:
            call_command(
                "reconcile_legacy", *arguments(kind, source), *form, *options,
                "--archive", str(path), stdout=out, stderr=io.StringIO(),
            )  # fmt: skip
        except CommandError as error:
            failure = str(error)
        return out.getvalue() if text else json.loads(out.getvalue()), failure

    return command


@pytest.fixture
def compare(files: Path) -> Compare:
    """The comparison alone, for a source changed in memory."""

    def run(source: Source | None = None, **changes: Any) -> Reconciliation:
        return reconcile.run(
            source or litedb(), Media(files, 2**20), Choices(**(CHOICES | changes))
        )

    return run


def check(result: Reconciliation, number: int, subject: str) -> Check:
    (found,) = [c for c in vehicle(result, number).checks if c.subject == subject]
    return found


def vehicle(result: Reconciliation, number: int) -> VehicleResult:
    (found,) = [v for v in result.vehicles if v.plan.id == number]
    return found


def codes(found: Check) -> list[str]:
    return [reason.code for reason in found.reasons]


def losses(result: Reconciliation) -> list[tuple[int, str, str]]:
    return [(vehicle.plan.id, subject, loss.code) for vehicle, subject, loss in result.losses]


def change(source: Source, table: str, number: int, **values: Any) -> Source:
    (record,) = [r for r in source.documents[table] if r["Id"] == number]
    record.update(values)
    return source


def add(source: Source, table: str, like: int, **values: Any) -> int:
    """Another record like one that is there."""
    (record,) = [r for r in source.documents[table] if r["Id"] == like]
    number: int = max(r["Id"] for r in source.documents[table]) + 1
    source.documents[table].append(record | {"Id": number} | values)
    return number


# LubeLogger's side


@pytest.mark.parametrize("name", ["primary", "sparse"])
def test_its_rules_are_followed_as_its_own_code_does(name: str) -> None:
    source = litedb(name)
    for document, known in zip(source.documents["vehicles"], lubelogger(name), strict=True):
        found, expected = figures(source, document), known["average"]
        assert found.total == Decimal(known["total_cost"])
        assert (found.highest, found.lowest) == (known["highest_reading"], known["lowest_reading"])
        assert len(found.average.shares) == expected["records"]
        assert found.average.distance == expected["distance"]
        # The energy of a session is a quotient, which C# and Python cut at different digits.
        assert abs(found.average.quantity - Decimal(expected["quantity"])) < Decimal("1e-20")
        shown = found.average.per_unit or Decimal(0)
        assert f"{shown:.2f}" == f"{Decimal(expected['distance_per_unit']):.2f}"
        per_100 = 100 / shown if shown else Decimal(0)
        assert f"{per_100:.2f}" == f"{Decimal(expected['units_per_100']):.2f}"


def test_an_average_of_nothing_is_none() -> None:
    assert Average().per_unit is None
    level = {"Id": 1, "Date": date(2026, 1, 1), "Mileage": 10, "Gallons": 5, "StartingSoc": 50,
             "EndingSoc": 50, "IsFillToFull": True, "MissedFuelUp": False}  # fmt: skip
    # Without a change of the battery level there is nothing to divide by.
    assert average([level, level | {"Id": 2, "Mileage": 20}], electric=True).shares == {}


# What is the same and what differs


@pytest.mark.parametrize("kind", KINDS)
def test_every_figure_is_the_same_or_explained(
    import_: Import, reconcile_: Reconcile, people: tuple[User, User], kind: str
) -> None:
    import_(kind, *MAPPED)
    report, failure = reconcile_(kind, *MAPPED, *LOST)
    assert (report["ready"], failure, report["problems"]) == (True, "", [])
    for found, known, held in zip(
        report["vehicles"], lubelogger("primary"), facts("primary")["vehicles"], strict=True
    ):
        by_subject = {figure["subject"]: figure for figure in found["figures"]}
        spending = by_subject["spending"]
        assert spending["lubelogger"] == spending["odometrix"] == known["total_cost"]
        electric = held["energy"]["unit"] == "kWh"
        quantity = by_subject["energy" if electric else "fuel"]
        assert Decimal(quantity["odometrix"]) == Decimal(held["energy"]["quantity"])
        assert quantity["status"] == "same"
        cumulative = by_subject["cumulative_distance"]
        assert cumulative["lubelogger"] == str(known["highest_reading"])
        logged = by_subject["logged_distance"]
        assert int(logged["lubelogger"]) == known["highest_reading"] - known["lowest_reading"]
        economy = by_subject["charging_efficiency" if electric else "fuel_economy"]
        assert f"{Decimal(economy['lubelogger']):.2f}" == known["average"]["distance_per_unit"]
        # Every record is in one place, and every difference has a reason.
        for table, count in held["records"].items():
            tally = found["records"].get(table, {"source": 0})
            assert tally["source"] == count
            assert sum(tally.values()) == 2 * count
            assert not tally.get("lost")
        for figure in found["figures"]:
            assert (figure["status"] == "same") == (figure["reasons"] == [])
    status = {
        (found["id"], figure["subject"]): [r["code"] for r in figure["reasons"]]
        for found in report["vehicles"]
        for figure in found["figures"]
        if figure["status"] != "same"
    }
    assert status == {
        (XSR, "odometer"): ["meter_replaced"],
        (VARIO, "fuel_economy"): ["no_reading"],
        (ELECTRIC, "charging_efficiency"): ["battery_levels"],
        (ERTIGA, "cumulative_distance"): ["meter_unknown"],
        (ERTIGA, "logged_distance"): ["meter_unknown"],
        (ERTIGA, "odometer"): ["meter_unknown"],
        (ERTIGA, "fuel_economy"): ["open"],
    }


def test_the_new_rules_come_closer_to_the_distance_really_driven(
    bring: Bring, compare: Compare
) -> None:
    """The generator knows what each vehicle covered, whatever its odometer said."""
    bring()
    result, truth = compare(), generator().primary()
    for number in (AVANZA, XSR, VARIO, ELECTRIC, ERTIGA):
        driven = [km for _, km in truth._distance[number]]
        found = check(result, number, "cumulative_distance")
        assert found.before is not None and found.here is not None
        if number != ERTIGA:
            assert found.here == driven[-1]
            continue
        # LubeLogger loses everything after the swap. Here only the two days around it are.
        assert driven[-1] - found.before > 13_000
        assert 0 <= driven[-1] - found.here < 100


@pytest.mark.parametrize("source", ["primary", "sparse"])
def test_both_databases_give_the_same_report(
    import_: Import, reconcile_: Reconcile, people: tuple[User, User], source: str
) -> None:
    options = MAPPED if source == "primary" else MAPPED_SPARSE
    import_("litedb", *options, source=source)
    first, second = (reconcile_(kind, *options, source=source, name="one")[0] for kind in KINDS)
    # The second run found the archive of the first one and compared it with the other database.
    assert (first["archive"].pop("existed"), second["archive"].pop("existed")) == (False, True)
    assert (first["source"].pop("kind"), second["source"].pop("kind")) == KINDS
    assert first == second


@pytest.mark.parametrize("kind", KINDS)
def test_a_sparse_history_has_no_figures_to_explain(
    import_: Import, reconcile_: Reconcile, people: tuple[User, User], kind: str
) -> None:
    import_(kind, *MAPPED_SPARSE, source="sparse")
    report, failure = reconcile_(kind, *MAPPED_SPARSE, source="sparse")
    assert (report["ready"], failure) == (True, "")
    (beat,) = report["vehicles"]
    assert beat["figures"] == []
    assert beat["records"] == {
        "servicerecords": {"source": 6, "here": 6, "archive": 0, "removed": 0, "lost": 0}
    }


@pytest.mark.parametrize("kind", KINDS)
def test_periods_schedules_and_files_are_compared(
    import_: Import, reconcile_: Reconcile, people: tuple[User, User], kind: str
) -> None:
    import_(kind, *MAPPED)
    report, _ = reconcile_(kind, *MAPPED, *LOST)
    avanza, xsr, _, _, ertiga = report["vehicles"]
    assert (ertiga["archived"], ertiga["purchased_at"], ertiga["sold_at"]) == (
        True, "2019-02-01", "2022-11-20",
    )  # fmt: skip
    assert (ertiga["first_date"], ertiga["last_date"]) == ("2019-02-06", "2022-11-20")
    assert ertiga["schedules"] == {"same": 1}
    assert avanza["schedules"] == {"same": 3}  # Two reminders and a plan.
    (chain,) = [r for r in xsr["reminders"] if r["table"] == "reminderrecords"]
    # Both numbers, because the odometer that they mean is not the same.
    difference = int(litedb().documents["vehicles"][1]["OdometerDifference"])
    assert int(chain["stored_odometer"]) - difference == int(chain["due_odometer"]["value"])
    assert avanza["files"] == {"original": 3, "archive": 1}  # An SVG is no photo here.
    assert xsr["files"] == {"original": 1, "gone": 1}


@pytest.mark.parametrize("kind", KINDS)
def test_the_text_separates_rules_from_missing_data(
    import_: Import, reconcile_: Reconcile, people: tuple[User, User], kind: str
) -> None:
    import_(kind, *MAPPED)
    text, failure = reconcile_(kind, *MAPPED, *LOST, text=True)
    assert not failure
    assert "Everything is here or in the archive. You can switch." in text
    assert "Settle first" not in text
    purpose, _, rest = text.partition("Different on purpose")[2].partition("Missing in LubeLogger")
    missing, _, rest = rest.partition("Only in the archive")
    archived, _, rest = rest.partition("Changed here since")
    assert "Suzuki Ertiga GL, Cumulative distance, Distance while logged" in purpose
    assert "Efficiency: LubeLogger estimates the energy used from the battery levels" in purpose
    assert "Purchase date “17/08/2022” became 2022-08-17" in purpose
    assert "Fuel economy: Next to a full tank without a reading" in missing
    assert "Purchase price stays empty. 0 means that nobody entered it." in missing
    assert "Records: Planner 1, Supplies 1, Equipment 2, Inspections 1" in archived
    assert "Vehicles, ExtraFields: Tyre size: A custom field. Record 1." in archived
    assert "Nothing." in rest
    for private in ("238000000", "synthetic-", "@example.com", "Oil change", "Tyre pressure"):
        assert private not in text


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("kind", KINDS)
def test_it_changes_neither_side(
    import_: Import, reconcile_: Reconcile, people: tuple[User, User], media: Path, kind: str
) -> None:
    import_(kind, *MAPPED)
    own = str(connection.settings_dict["NAME"])

    def state() -> Any:
        return rows_of(own), rows_of("legacy_primary"), files_of(data("primary")), files_of(media)

    before = state()
    assert reconcile_(kind, *MAPPED, *LOST)[1] == ""
    assert state() == before


def test_every_finding_of_an_import_is_sorted() -> None:
    """A new conversion has to say whether it is a rule, missing data or only in the archive."""
    root = Path(importing.__file__).parent
    said: set[str] = set()
    for name in ("preview", "records", "reminders"):
        text = (root / f"{name}.py").read_text()
        said |= set(re.findall(r'\bnote\(\s*(?:work,\s*|entry,\s*)?"([a-z_]+)"', text))
        said |= set(re.findall(r'_note(?:_entry|_on)?\(\s*(?:entry,\s*)?"([a-z_]+)"', text))
    assert len(said) > 30
    assert said == verdict.FINDINGS.keys() | verdict.DOUBTS
    assert not verdict.FINDINGS.keys() & verdict.DOUBTS


# Values that Odometrix has no place for


def test_every_missing_amount_is_accounted_for(bring: Bring, compare: Compare) -> None:
    source = litedb()
    refund = add(source, "taxrecords", 1, Cost=Decimal(-250_000))
    undated = add(source, "servicerecords", 1, Date=None, Cost=Decimal(90_000))
    negative = add(source, "servicerecords", 1, Cost=Decimal(-10_000))
    fine = add(source, "taxrecords", 1, Cost=Decimal("0.0004"))
    bring(source)
    found = check(compare(source), AVANZA, "spending")
    assert found.status is Status.DIFFERS
    assert {r.code: (r.kind, r.records, r.amount) for r in found.reasons} == {
        "archived": (
            Kind.ARCHIVED,
            [("servicerecords", undated), ("taxrecords", refund)],
            Decimal(160_000),
        ),
        "not_storable": (Kind.ARCHIVED, [("servicerecords", negative)], Decimal(10_000)),
        "rounded": (Kind.RULE, [("taxrecords", fine)], Decimal("-0.0004")),
    }
    assert found.before is not None
    assert found.here == found.before + sum((r.amount or 0 for r in found.reasons), Decimal(0))


def test_payments_outside_the_ownership_count_in_history_alone(
    bring: Bring, compare: Compare
) -> None:
    source = litedb()
    early = add(source, "taxrecords", 1, Date=date(2021, 3, 1), Cost=Decimal(500_000))
    bring(source)
    result = compare(source)
    assert check(result, AVANZA, "spending").status is Status.SAME
    stats = check(result, AVANZA, "spending_in_stats")
    assert (stats.status, codes(stats)) == (Status.DIFFERS, ["outside_ownership"])
    assert stats.reasons[0].records == [("taxrecords", early)]
    assert stats.reasons[0].amount == Decimal(-500_000)


def test_engine_hours_are_no_distance(bring: Bring, compare: Compare) -> None:
    source = change(litedb(), "vehicles", VARIO, UseHours=True)
    bring(source)
    result = compare(source)
    assert losses(result) == []
    distance = check(result, VARIO, "cumulative_distance")
    assert (distance.here, codes(distance)) == (None, ["reading_archived"])
    assert vehicle(result, VARIO).tables["odometerrecords"].archive == 2
    economy = check(result, VARIO, "fuel_economy")
    assert (economy.here, codes(economy)) == (None, ["before_full", "no_reading"][1:])


def test_records_of_no_vehicle_are_only_in_the_archive(bring: Bring, compare: Compare) -> None:
    source = litedb()
    add(source, "servicerecords", 1, VehicleId=77)
    add(source, "supplyrecords", 1, VehicleId=0)
    bring(source)
    result = compare(source)
    assert dict(result.unassigned) == {"servicerecords": 1, "supplyrecords": 1}
    assert losses(result) == []


def test_a_photo_that_breaks_off_is_only_in_the_archive(
    bring: Bring, compare: Compare, files: Path
) -> None:
    """Its header looks fine, so only decoding shows it. That is no loss the import could mend."""
    (picture,) = (files / "images").iterdir()
    picture.write_bytes(picture.read_bytes()[:3000])
    bring()
    result = compare()
    assert vehicle(result, AVANZA).files[FilePlace.ARCHIVE] == 1
    assert losses(result) == []


@pytest.mark.parametrize(
    ("changes", "code"),
    [
        ({"MissedFuelUp": True}, "missed"),
        ({"Gallons": Decimal(0)}, "no_quantity"),
    ],
)
def test_partial_fills_before_a_gap_are_explained(
    bring: Bring, compare: Compare, changes: dict[str, Any], code: str
) -> None:
    """The Avanza's 9th fill-up is partial, so the 10th decides whether its litres count."""
    source = change(litedb(), "gasrecords", 10, **changes)
    bring(source)
    economy = check(compare(source), AVANZA, "fuel_economy")
    assert (economy.status, codes(economy)) == (Status.DIFFERS, [code])
    assert ("gasrecords", 9) in economy.reasons[0].records


def test_partial_fills_before_the_first_full_tank_are_explained(
    bring: Bring, compare: Compare
) -> None:
    source = change(litedb(), "gasrecords", 1, IsFillToFull=False)
    bring(source)
    economy = check(compare(source), AVANZA, "fuel_economy")
    assert codes(economy) == ["before_full"]
    assert economy.reasons[0].records == [("gasrecords", 1), ("gasrecords", 2)]


def test_a_contradicting_reading_is_explained(bring: Bring, compare: Compare) -> None:
    source = change(litedb(), "odometerrecords", 63, Mileage=99_999)
    add(source, "odometerrecords", 63, Mileage=76_200, Date=date(2026, 6, 25))
    bring(source)
    result = compare(source)
    distance = check(result, AVANZA, "cumulative_distance")
    assert (distance.before, distance.here) == (Decimal(99_999), Decimal(76_200))
    assert codes(distance) == ["out_of_line"]
    assert losses(result) == []


@pytest.mark.parametrize("kind", KINDS)
def test_miles_and_gallons_reconcile_as_well(
    import_: Import, reconcile_: Reconcile, people: tuple[User, User], kind: str
) -> None:
    """Both sides are compared exactly, although the app stores a rounded number of kilometres."""
    options = [{"km": "mi", "litre": "gallon"}.get(option, option) for option in MAPPED]
    import_(kind, *options)
    report, failure = reconcile_(kind, *options, *LOST)
    assert not failure
    avanza = {figure["subject"]: figure for figure in report["vehicles"][0]["figures"]}
    assert {figure["status"] for figure in avanza.values()} == {"same"}
    assert Decimal(avanza["cumulative_distance"]["odometrix"]) == 76131 * Decimal("1.609344")
    assert avanza["fuel_economy"]["unit"] == "mi/gallon"
    assert f"{Decimal(avanza['fuel_economy']['odometrix']):.2f}" == "12.38"


# What its owner did since


def test_what_an_owner_changed_is_no_loss(bring: Bring, compare: Compare) -> None:
    bring()
    sari = User.objects.get(username="sari")
    avanza = legacy(AVANZA)
    tax = avanza.records.filter(expense__label="Pajak tahunan").earliest("occurred_at")
    change_record(avanza.garage, sari, tax.pk, 1, {
        "expense": {
            "client_id": tax.client_id, "vehicle_id": avanza.pk, "occurred_at": tax.occurred_at,
            "total_amount": Decimal(3_000_000), "currency": "IDR",
            "expense": {"category": "registration_tax", "label": "Pajak tahunan"},
        },
    })  # fmt: skip
    camera = avanza.records.get(description="Dash camera")
    change_record(avanza.garage, sari, camera.pk, 1, None)
    insurance = avanza.reminders.get(title="Renew insurance", due_date__isnull=False)
    delete_reminder(avanza.garage, insurance.pk, 1, actor=sari)
    planned = avanza.reminders.get(title="Renew insurance")
    complete_reminder(avanza.garage, planned.pk, 1, actor=sari)
    remove_photo(avanza, actor=sari)
    update_vehicle(avanza, actor=sari, name="Family car", powertrain=Powertrain.HYBRID)

    result = compare()
    assert losses(result) == []
    spending = check(result, AVANZA, "spending")
    assert spending.status is Status.CHANGED
    assert {r.code: r.amount for r in spending.reasons} == {
        "changed": Decimal(-120_000), "removed": Decimal(-1_150_000),
    }  # fmt: skip
    found = vehicle(result, AVANZA)
    assert found.tables["upgraderecords"].removed == found.tables["reminderrecords"].removed == 1
    assert found.schedules == {"changed": 1, "removed": 1, "same": 1}
    assert found.files[FilePlace.REMOVED] == 1
    assert {(d.name, d.here) for d in found.details} == {
        ("name", "Family car"), ("powertrain", "hybrid"),
    }  # fmt: skip


def test_records_added_here_since_do_not_count(bring: Bring, compare: Compare) -> None:
    bring()
    before = [vars(c) for c in vehicle(compare(), AVANZA).checks]
    avanza = legacy(AVANZA)
    record = Record.objects.create(
        garage=avanza.garage, vehicle=avanza, author=avanza.garage.personal_owner,
        client_id="6a0e1b9e-0000-4000-8000-000000000001", record_type="expense",
        occurred_at="2026-07-01T05:00:00Z", total_amount=5, currency="IDR",
    )  # fmt: skip
    ReadingDetail.objects.create(
        record=record, entered_value=Decimal(90_000), entered_unit="km", odometer_km=Decimal(90_000)
    )
    assert [vars(c) for c in vehicle(compare(), AVANZA).checks] == before


def test_a_powertrain_changed_here_explains_a_missing_average(
    bring: Bring, compare: Compare
) -> None:
    bring()
    sari = User.objects.get(username="sari")
    for number, subject in ((ELECTRIC, "charging_efficiency"), (AVANZA, "fuel_economy")):
        car = legacy(number)
        update_vehicle(car, actor=sari, powertrain=Powertrain.PLUG_IN_HYBRID)
        found = check(compare(), number, subject)
        assert (found.status, found.here) == (Status.CHANGED, None)
        assert "powertrain" in codes(found)


# What is lost


def test_a_vehicle_that_was_never_imported_is_lost(
    import_: Import, reconcile_: Reconcile, people: tuple[User, User]
) -> None:
    report, failure = reconcile_("litedb", *MAPPED, *LOST)
    assert failure == "Do not switch yet. 5 things are left to settle."
    assert not report["ready"]
    assert {(p["code"], p["vehicle"]) for p in report["problems"]} == {
        ("no_vehicle", number) for number in range(1, 6)
    }
    assert report["archive"]["verified"]  # It is worth having anyway.
    import_("litedb", *MAPPED)
    assert reconcile_("litedb", *MAPPED, *LOST, name="after")[1] == ""


def test_records_that_are_gone_are_lost(bring: Bring, compare: Compare) -> None:
    """Deleted behind the app's back, so that nothing remembers them. Another import mends it."""
    bring()
    camera = legacy(AVANZA).records.filter(description="Dash camera")
    chain = legacy(XSR).reminders.filter(title="Replace chain set")
    camera.delete(), chain.delete()
    result = compare()
    assert (AVANZA, "", "missing") in losses(result)
    assert (AVANZA, "spending", "missing") in losses(result)
    assert check(result, AVANZA, "spending").status is Status.LOST
    assert vehicle(result, AVANZA).tables["upgraderecords"].lost == 1
    # The import remembers this one, so it takes it for deleted by its owner.
    assert vehicle(result, XSR).tables["reminderrecords"].removed == 1
    bring()
    assert losses(compare()) == []


@pytest.mark.parametrize(
    ("damage", "expected"),
    [
        (
            lambda: Record.objects.filter(description="Dash camera").update(total_amount=1),
            {(AVANZA, "", "different"), (AVANZA, "spending", "different")},
        ),
        (
            lambda: Record.objects.filter(description="Dash camera").update(description="Camera"),
            {(AVANZA, "", "different")},
        ),
        (
            lambda: Record.objects.filter(maintenance__items__position=1).update(notes=""),
            {(AVANZA, "", "different")},
        ),
        (
            lambda: Reminder.objects.filter(title="Annual check").update(due_date="2027-06-08"),
            {(ELECTRIC, "", "different")},
        ),
        (
            lambda: Schedule.objects.filter(vehicle__model="Vario 160").update(every=46),
            {(VARIO, "", "different")},
        ),
    ],
)
def test_a_value_that_changed_by_itself_is_lost(
    bring: Bring,
    compare: Compare,
    damage: Callable[[], Any],
    expected: set[tuple[int, str, str]],
) -> None:
    """A correction raises the version. Without one, the difference has no innocent reason."""
    bring()
    damage()
    assert set(losses(compare())) == expected


def test_damaged_and_missing_files_are_lost(bring: Bring, compare: Compare) -> None:
    bring()
    receipt = legacy(ERTIGA).attachments.get()
    content = default_storage.open(receipt.file.name).read()
    default_storage.delete(receipt.file.name)
    default_storage.save(receipt.file.name, ContentFile(content[:-1] + b"?"))
    default_storage.delete(legacy(VARIO).attachments.get().file.name)
    default_storage.delete(legacy(AVANZA).photo.name)
    legacy(XSR).attachments.all().delete()
    result = compare()
    assert losses(result) == [(number, "", "file") for number in (AVANZA, XSR, VARIO, ERTIGA)]
    messages = [loss.message for _, _, loss in result.losses]
    assert messages[1] == "A file is not attached. Run import_legacy again."
    assert vehicle(result, ERTIGA).files == {FilePlace.LOST: 1}


def test_a_removed_attachment_is_no_loss(bring: Bring, compare: Compare) -> None:
    bring()
    vario = legacy(VARIO)
    receipt = vario.attachments.get()
    budi = User.objects.get(username="budi")
    remove_attachment(vario.garage, actor=budi, client_id=receipt.client_id)
    result = compare()
    assert vehicle(result, VARIO).files == {FilePlace.REMOVED: 1}
    assert losses(result) == []


def test_a_figure_that_nothing_explains_is_lost(
    bring: Bring, compare: Compare, monkeypatch: pytest.MonkeyPatch
) -> None:
    """If the rules here changed unnoticed, every record could match and a total still not."""
    bring()

    def shorter(car: Vehicle, only: Any) -> Any:
        found = vehicle_distance(car, only)
        return type(found)(found.readings[:-1])

    monkeypatch.setattr(reconcile, "vehicle_distance", shorter)
    result = compare()
    assert (AVANZA, "cumulative_distance", "unexplained") in losses(result)

    monkeypatch.undo()

    def forgets_an_interval(*args: Any, **more: Any) -> Any:
        ((car, report),) = garage_fuel(*args, **more)
        report.distance_km = (report.distance_km or 0) - report.intervals.pop().distance_km
        return [(car, report)]

    monkeypatch.setattr(reconcile, "garage_fuel", forgets_an_interval)
    assert (AVANZA, "fuel_economy", "unexplained") in losses(compare())


# The options


def test_it_asks_for_every_choice_of_the_import(
    import_: Import, people: tuple[User, User], tmp_path: Path
) -> None:
    """An import that is complete needs none of them again. A comparison without them is none."""
    import_("litedb", *MAPPED)
    import_("litedb", *MAPPED[: MAPPED.index("--class")])
    errors = io.StringIO()
    with pytest.raises(CommandError, match="decisions are left"):
        call_command(
            "reconcile_legacy", *arguments("litedb", "primary"),
            *MAPPED[: MAPPED.index("--class")], "--archive", str(tmp_path / "a.zip"),
            stderr=errors,
        )  # fmt: skip
    for asked in (
        "--class 1=car", "--purchased 3=", "--currency", "--distance-unit", "--fuel-unit",
        "--meter-replaced 2=",
    ):  # fmt: skip
        assert asked in errors.getvalue()
    assert not (tmp_path / "a.zip").exists()


@pytest.mark.parametrize("changes", [{"distance_unit": "mi"}, {"replaced": {XSR: None}}])
def test_other_choices_than_those_of_the_import_are_refused(
    bring: Bring, compare: Compare, changes: dict[str, Any]
) -> None:
    bring()
    with pytest.raises(importing.Unresolved) as caught:
        compare(**changes)
    assert {problem.code for problem in caught.value.preview.problems} == {"other_choices"}
    assert "nothing can be compared otherwise" in caught.value.preview.problems[0].message


def test_another_fuel_unit_is_no_match(bring: Bring, compare: Compare) -> None:
    """Nothing here says which one the import had, so every fill-up shows up as different."""
    bring()
    assert (AVANZA, "", "different") in losses(compare(fuel_unit="gallon"))


@pytest.mark.parametrize("accepted", [0, 1])
def test_a_lost_receipt_has_to_be_accepted(
    import_: Import, reconcile_: Reconcile, people: tuple[User, User], accepted: int
) -> None:
    import_("litedb", *MAPPED)
    options = ("--accept-lost-files", str(accepted))
    text, failure = reconcile_("litedb", *MAPPED, *options, text=True)
    assert facts("primary")["missing_files"][0] in text  # It is listed either way.
    assert bool(failure) is not bool(accepted)
    if failure:
        assert "accept that with --accept-lost-files 1" in text
        assert "You can switch" not in text


def test_the_wrong_media_directory_is_no_success(
    import_: Import, people: tuple[User, User], tmp_path: Path
) -> None:
    import_("litedb", *MAPPED)
    out = io.StringIO()
    empty = tmp_path / "empty"
    empty.mkdir()
    with pytest.raises(CommandError, match="Do not switch yet"):
        call_command(
            "reconcile_legacy", "--litedb", str(LEGACY / "primary/data/cartracker.db"),
            "--media", str(empty), *MAPPED, *LOST, "--archive", str(tmp_path / "a.zip"),
            stdout=out,
        )  # fmt: skip
    assert "The media directory holds neither images/ nor documents/" in out.getvalue()
    assert "8 files are not in the archive" in out.getvalue()
