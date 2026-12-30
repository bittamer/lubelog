"""An import adds every vehicle to its owner's garage once, or changes nothing at all."""

import io
import json
import threading
from collections.abc import Callable
from datetime import UTC, date
from decimal import Decimal
from pathlib import Path
from typing import Any

import pytest
from django.core.management import CommandError, call_command
from django.db import DatabaseError, connection, connections

from apps.accounts.models import User
from apps.attachments.models import Attachment
from apps.attachments.services import remove_attachments_of
from apps.garages.models import Garage
from apps.garages.services import ensure_personal_garage, update_garage
from apps.legacy import importing
from apps.legacy.details import Conversion, convert, day_of
from apps.legacy.media import Media
from apps.legacy.models import ImportedVehicle
from apps.legacy.preview import ChoiceError, Choices, build
from apps.legacy.sources import Person, Source, read_litedb
from apps.records.models import Record
from apps.vehicles.models import Vehicle, VehicleClass
from apps.vehicles.services import create_vehicle, update_vehicle

from .conftest import PASSWORD, Browser
from .legacy_sources import (
    CLASSES,
    DETAILS,
    KINDS,
    MAPPED,
    MAPPED_SPARSE,
    OWNERS,
    READER,
    address,
    arguments,
    data,
    files_of,
    rows_of,
)  # fmt: skip

Import = Callable[..., Any]
NAMES = (
    "garage__personal_owner__username", "legacy_origin__author__username", "name", "make", "model",
    "year", "license_plate", "vehicle_class", "powertrain", "purchased_at", "purchase_price",
    "purchase_currency", "sold_at", "sale_price", "sale_currency",
)  # fmt: skip
# By legacy number. The Avanza was open to two people, so the source names no author.
EXPECTED = {
    1: ("sari", None, "Toyota Avanza 1.5 G", "Toyota", "Avanza 1.5 G", 2021, "B 0001 SYN", "car",
        "combustion", date(2021, 3, 10), Decimal(238_000_000), "IDR", None, None, ""),
    2: ("sari", "sari", "Yamaha XSR 155", "Yamaha", "XSR 155", 2022, "B 0002 SYN", "motorcycle",
        "combustion", date(2022, 1, 15), Decimal(37_500_000), "IDR", None, None, ""),
    3: ("budi", "budi", "Honda Vario 160", "Honda", "Vario 160", 2022, "B 0003 SYN", "motorcycle",
        "combustion", date(2022, 8, 17), None, "", None, None, ""),
    4: ("sari", "sari", "Wuling Air EV Long Range", "Wuling", "Air EV Long Range", 2023,
        "B 0004 SYN", "car", "battery_electric", date(2023, 6, 1), Decimal(299_500_000), "IDR",
        None, None, ""),
    5: ("sari", "sari", "Suzuki Ertiga GL", "Suzuki", "Ertiga GL", 2015, "B 0005 SYN", "car",
        "combustion", date(2019, 2, 1), Decimal(128_000_000), "IDR", date(2022, 11, 20),
        Decimal(119_000_000), "IDR"),
}  # fmt: skip


@pytest.fixture
def import_(legacy_databases: None, monkeypatch: pytest.MonkeyPatch) -> Import:
    """Run the command as an operator does. PostgreSQL is read by somebody without the secrets."""

    def command(kind: str, *options: str, source: str = "primary", text: bool = False) -> Any:
        monkeypatch.setenv("ODX_LEGACY_DATABASE", address(f"legacy_{source}", READER))
        out = io.StringIO()
        form = [] if text else ["--json"]
        call_command(
            "import_legacy", *arguments(kind, source), *form, *options, stdout=out,
            stderr=io.StringIO(),
        )  # fmt: skip
        return out.getvalue() if text else json.loads(out.getvalue())

    return command


def refused(import_: Import, *options: str, kind: str = "litedb", source: str = "primary") -> str:
    """What the command says when it turns the choices down."""
    errors = io.StringIO()
    with pytest.raises(CommandError, match=r"left\. Nothing was changed\."):
        call_command("import_legacy", *arguments(kind, source), *options, stderr=errors)
    return errors.getvalue()


def stored() -> dict[int, tuple[Any, ...]]:
    return {
        row[0]: row[1:] for row in Vehicle.objects.values_list("legacy_origin__legacy_id", *NAMES)
    }


def litedb(source: str = "primary") -> Source:
    return read_litedb(data(source) / "cartracker.db", UTC)


def bring(source: Source, **changes: Any) -> importing.Import:
    """Import a source that a test changed. The changes replace the usual choices."""
    choices: dict[str, Any] = {
        "people": {"sari": "sari", "budi": "budi"},
        "vehicles": {1: "sari"},
        "classes": dict.fromkeys(range(1, 6), VehicleClass.CAR),
        "purchased": {3: date(2022, 8, 17)},
        "currency": "IDR",
        "distance_unit": "km",
        "fuel_unit": "litre",
        "replaced": {2: date(2024, 5, 18)},
    }
    return importing.run(source, Media(data("primary"), 2**20), Choices(**(choices | changes)))


def delete(vehicle: Vehicle) -> None:
    """As its owner does it in the app, which leaves the IDs of its files behind."""
    remove_attachments_of(vehicle)
    vehicle.reminders.all().delete()
    vehicle.schedules.all().delete()
    vehicle.records.all().delete()
    vehicle.delete()


# What arrives


@pytest.mark.parametrize("kind", KINDS)
def test_vehicles_arrive_with_identity_and_ownership(
    import_: Import, people: tuple[User, User], kind: str
) -> None:
    report = import_(kind, *MAPPED)
    assert stored() == EXPECTED
    archived = Vehicle.objects.exclude(archived_at=None).values_list("legacy_origin__legacy_id")
    assert list(archived) == [(5,)]
    ids = {str(pk): n for pk, n in ImportedVehicle.objects.values_list("vehicle_id", "legacy_id")}
    assert [ids[v["vehicle_id"]] for v in report["imported"]] == [1, 2, 3, 4, 5]
    assert all(v["added"] for v in report["imported"])


@pytest.mark.parametrize("kind", KINDS)
def test_a_sparse_vehicle_stays_sparse(
    import_: Import, people: tuple[User, User], kind: str
) -> None:
    """Nothing but a make, a model and a year. No price means that no currency is asked for."""
    report = import_(kind, *MAPPED_SPARSE, source="sparse")
    assert stored() == {
        1: ("sari", "sari", "Honda Beat", "Honda", "Beat", 2020, "", "motorcycle", "combustion",
            None, None, "", None, None, ""),
    }  # fmt: skip
    assert Vehicle.objects.get().archived_at is None
    assert [c["field"] for c in report["vehicles"][0]["conversions"]] == ["PurchasePrice"]


def test_only_owners_find_their_vehicles(
    import_: Import, people: tuple[User, User], new_browser: Callable[[], Browser]
) -> None:
    """Budi could open the Avanza and the XSR before. Garages are personal, so that ends."""
    stranger = User.objects.create_superuser("owner", PASSWORD)
    other = ensure_personal_garage(stranger)
    import_("litedb", *MAPPED)
    expected = {"sari": {1, 2, 4, 5}, "budi": {3}, "owner": set()}
    numbers = {str(o.vehicle_id): o.legacy_id for o in ImportedVehicle.objects.all()}
    for name, legacy in expected.items():
        user = User.objects.get(username=name)
        user.set_password(PASSWORD)
        user.save()
        browser = new_browser()
        assert browser.login(name).status_code == 200
        for garage in Garage.objects.all():
            answer = browser.get(f"garages/{garage.pk}/vehicles/?archived=true")
            if garage.personal_owner_id != user.pk:
                assert answer.status_code == 404
        own = ensure_personal_garage(user)
        assert set(own.vehicles.values_list("legacy_origin__legacy_id", flat=True)) == legacy
        listed = browser.get(f"garages/{own.pk}/vehicles/").json()["vehicles"]
        assert {numbers[v["id"]] for v in listed} <= legacy
    assert not other.vehicles.exists()


def test_authors_stay_apart_from_owners(import_: Import, people: tuple[User, User]) -> None:
    """The XSR was Sari's there, whoever gets it here. Two names of one person name an author."""
    import_("litedb", *MAPPED, "--vehicle", "2=budi")
    assert stored()[2][:2] == ("budi", "sari")
    for vehicle in Vehicle.objects.all():
        delete(vehicle)
    import_("litedb", "--user", "sari=budi", "budi=budi", *DETAILS)
    assert {row[:2] for row in stored().values()} == {("budi", "budi")}


def test_an_unmapped_person_is_no_author(import_: Import, people: tuple[User, User]) -> None:
    owners = [f"{n}=sari" for n in range(1, 6)]
    report = import_("litedb", "--vehicle", *owners, *DETAILS)
    assert {row[:2] for row in stored().values()} == {("sari", None)}
    (finding,) = [f for f in report["findings"] if f["code"] == "no_author"]
    assert finding["records"] == [1, 2, 3, 4, 5]


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("kind", KINDS)
def test_the_source_stays_as_it_was(
    import_: Import, people: tuple[User, User], media: Any, kind: str
) -> None:
    before = rows_of("legacy_primary"), files_of(data("primary"))
    import_(kind, *MAPPED)
    assert Vehicle.objects.count() == 5
    assert (rows_of("legacy_primary"), files_of(data("primary"))) == before


@pytest.mark.parametrize("kind", KINDS)
def test_the_report_names_what_changed(
    import_: Import, people: tuple[User, User], kind: str
) -> None:
    vario = import_(kind, *MAPPED)["vehicles"][2]
    assert [(c["field"], c["before"], c["after"]) for c in vario["conversions"]] == [
        ("PurchaseDate", "17/08/2022", "2022-08-17"),
        ("PurchasePrice", None, None),
    ]
    text = import_(kind, *MAPPED, "--installation", "again", text=True)
    assert "3. Honda Vario 160: added to the garage of “budi”" in text
    assert "5. Suzuki Ertiga GL, archived: added to the garage of “sari”" in text
    assert "Purchase date “17/08/2022” becomes 2022-08-17. Chosen by the operator." in text
    assert "Car, combustion, bought 2019-02-01 with a price, sold 2022-11-20 with a price" in text
    assert "The source does not tell hybrids apart. Records 1, 2, 3, 5." in text
    assert "Vehicles, ExtraFields: Tyre size (1, archive)" in text
    assert "They are still only in the source. Keep it." in text
    assert "Imported: vehicles 5, records 5" in text
    for private in ("238000000", "synthetic-", "@example.com"):
        assert private not in text


# What is refused


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("kind", KINDS)
@pytest.mark.parametrize(
    ("options", "reason"),
    [
        (DETAILS, "“Yamaha XSR 155” (vehicle 2) belongs to “sari”"),
        ((*OWNERS[:3], *DETAILS), "“sari” and “budi” share “Toyota Avanza 1.5 G”"),
        ((*OWNERS, *DETAILS[len(CLASSES) :]), "Say --class 5=car or --class 5=motorcycle"),
        ((*OWNERS, *CLASSES, "--currency", "IDR"), "(vehicle 3) was bought on “17/08/2022”"),
        ((*OWNERS, *DETAILS[:-2]), "Say which one its prices are in with --currency CODE"),
        ((*OWNERS, *DETAILS[:-1], "USD"), "The prices are in USD, but the garage “My garage”"),
        ((*MAPPED, "--sold", "5=2019-01-31"), "(vehicle 5) was sold before it was bought"),
    ],
)
def test_nothing_is_written_while_something_is_open(
    import_: Import,
    people: tuple[User, User],
    monkeypatch: pytest.MonkeyPatch,
    kind: str,
    options: tuple[str, ...],
    reason: str,
) -> None:
    monkeypatch.setenv("ODX_LEGACY_DATABASE", address("legacy_primary", READER))
    own = str(connection.settings_dict["NAME"])
    before = rows_of(own), rows_of("legacy_primary"), files_of(data("primary"))
    assert reason in refused(import_, *options, kind=kind)
    assert (rows_of(own), rows_of("legacy_primary"), files_of(data("primary"))) == before


def test_an_unknown_day_can_stay_open(import_: Import, people: tuple[User, User]) -> None:
    """A vehicle whose day of sale nobody knows any more is still a sold one."""
    report = import_("litedb", *MAPPED[:-3], "3=unknown", *MAPPED[-2:], "--sold", "5=unknown")
    assert Vehicle.objects.get(legacy_origin__legacy_id=3).purchased_at is None
    ertiga = Vehicle.objects.get(legacy_origin__legacy_id=5)
    assert (ertiga.sold_at, ertiga.is_archived) == (None, True)
    assert ertiga.sale_price == 119_000_000
    (change,) = report["vehicles"][4]["conversions"]
    assert (change["before"], change["after"]) == ("2022-11-20", None)


# All or nothing


@pytest.mark.django_db(transaction=True)
def test_a_failure_halfway_leaves_nothing(
    people: tuple[User, User], monkeypatch: pytest.MonkeyPatch
) -> None:
    before = rows_of(str(connection.settings_dict["NAME"]))
    create = create_vehicle

    def fails_at_the_fourth(*args: Any, **fields: Any) -> Vehicle:
        if fields["make"] == "Wuling":
            assert Vehicle.objects.count() == 3
            fields["vehicle_class"] = "boat"  # PostgreSQL refuses it.
        return create(*args, **fields)

    monkeypatch.setattr(importing, "create_vehicle", fails_at_the_fourth)
    with pytest.raises(DatabaseError, match="vehicles_known_class"):
        bring(litedb())
    after = rows_of(str(connection.settings_dict["NAME"]))
    before.pop("sequences"), after.pop("sequences")  # A rollback leaves a gap in the numbers.
    assert after == before
    monkeypatch.undo()
    assert len(bring(litedb()).added) == 5


@pytest.mark.django_db(transaction=True)
def test_what_was_not_stored_as_planned_is_taken_back(
    import_: Import, people: tuple[User, User], monkeypatch: pytest.MonkeyPatch
) -> None:
    create = create_vehicle

    def loses_a_day(*args: Any, **fields: Any) -> Vehicle:
        fields["sold_at"] = None
        return create(*args, **fields)

    monkeypatch.setattr(importing, "create_vehicle", loses_a_day)
    with pytest.raises(CommandError, match=r"\(vehicle 5\) was not stored as planned: sold_at"):
        import_("litedb", *MAPPED)
    assert not Vehicle.objects.exists()
    assert not ImportedVehicle.objects.exists()


@pytest.mark.django_db(transaction=True)
def test_a_currency_that_changes_meanwhile_stops_the_import(
    people: tuple[User, User], monkeypatch: pytest.MonkeyPatch
) -> None:
    sari, _ = people

    def slowly(*args: Any) -> Any:
        found = build(*args)
        update_garage(sari.personal_garage, actor=sari, currency="USD")
        return found

    monkeypatch.setattr(importing, "build", slowly)
    with pytest.raises(importing.Unresolved) as caught:
        bring(litedb())
    assert [p.code for p in caught.value.preview.problems] == ["other_currency"]
    assert not Vehicle.objects.exists()


# Once


@pytest.mark.parametrize("kinds", [KINDS, KINDS[::-1], ("litedb", "litedb")])
def test_repeating_an_import_adds_nothing(
    import_: Import, people: tuple[User, User], kinds: tuple[str, str]
) -> None:
    """Also from the other database of the same installation. What the owner changed since stays."""
    import_(kinds[0], *MAPPED)
    vehicle = Vehicle.objects.get(legacy_origin__legacy_id=1)
    update_vehicle(vehicle, actor=people[0], name="Family car", license_plate="B 9 NEW")
    before = list(Vehicle.objects.order_by("pk").values())
    report = import_(kinds[1], *MAPPED)
    assert list(Vehicle.objects.order_by("pk").values()) == before
    assert not any(v["added"] for v in report["imported"])
    assert report["imported"][0]["vehicle_id"] == str(vehicle.pk)
    assert {g["vehicles_added"] for g in report["garages"]} == {0}
    # Nothing about a vehicle that is here already has to be decided again.
    import_(kinds[1], *OWNERS)


def test_a_later_import_adds_only_what_is_new(people: tuple[User, User]) -> None:
    source = litedb()
    beat = litedb("sparse").documents["vehicles"][0] | {"Id": 6}
    assert len(bring(source).added) == 5
    delete(Vehicle.objects.get(legacy_origin__legacy_id=2))  # Its owner thought better of it.
    source.documents["vehicles"].append(beat)
    classes = dict.fromkeys(range(1, 7), VehicleClass.CAR)
    again = bring(source, vehicles={1: "sari", 6: "budi"}, classes=classes)
    assert set(again.added) == {2, 6}
    assert Vehicle.objects.count() == 6


@pytest.mark.django_db(transaction=True)
def test_two_imports_at_once_add_everything_once(people: tuple[User, User], media: Path) -> None:
    added, errors = [], []
    ready = threading.Barrier(2)

    def work() -> None:
        try:
            source = litedb()
            ready.wait(timeout=30)
            added.append(len(bring(source).added))
        except Exception as error:
            errors.append(error)
        finally:
            connections.close_all()

    threads = [threading.Thread(target=work) for _ in range(2)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=60)
    assert not errors
    assert sorted(added) == [0, 5]
    assert Vehicle.objects.count() == 5
    assert Record.objects.count() == 548
    # Both wrote their files ahead. Those of the second one are gone again.
    assert sum(path.is_file() for path in media.rglob("*")) == Attachment.objects.count() == 6


def test_another_vehicle_under_the_same_number_is_refused(
    import_: Import, people: tuple[User, User]
) -> None:
    """Every installation counts from 1. Without a name of its own, the second one stands out."""
    import_("litedb", *MAPPED)
    message = refused(import_, *MAPPED_SPARSE, source="sparse")
    assert "Vehicle 1 was imported before and is “Toyota Avanza 1.5 G” here" in message
    assert "--installation" in message
    assert Vehicle.objects.count() == 5
    import_("litedb", *MAPPED_SPARSE, "--installation", "Rina", source="sparse")
    import_("litedb", *MAPPED_SPARSE, "--installation", "rina", source="sparse")
    assert Vehicle.objects.count() == 6


def test_a_repeated_import_moves_nothing(import_: Import, people: tuple[User, User]) -> None:
    import_("litedb", *MAPPED)
    message = refused(import_, *OWNERS[:-1], "1=budi", *DETAILS)
    assert "imported before, into another garage than that of “budi”" in message
    assert stored() == EXPECTED


# Conversions


def test_values_the_app_cannot_hold_are_converted_and_named(people: tuple[User, User]) -> None:
    vehicle: dict[str, Any] = {
        "Id": 7, "Make": "M" * 61, "Model": " Long\0 " + "x" * 30, "LicensePlate": "P" * 21,
        "Year": 21, "PurchaseDate": " ", "SoldDate": "soon", "PurchasePrice": Decimal("1.23456"),
        "SoldPrice": -5, "IsElectric": None,
    }  # fmt: skip
    found = convert(vehicle, {})
    assert found.archived
    assert found.unclear == ["SoldDate"]
    assert found.fields["make"] == "M" * 59 + "…"
    assert found.fields["model"] == "Long " + "x" * 30
    assert found.fields["license_plate"] == "P" * 19 + "…"
    assert found.fields["name"] == "M" * 61 + " Long " + "x" * 12 + "…"
    assert found.fields["year"] is None
    assert found.fields["purchase_price"] == Decimal("1.235")
    assert found.fields["sale_price"] is None
    assert [c.field for c in found.conversions] == [
        "Make", "LicensePlate", "Year", "PurchasePrice", "SoldPrice",
    ]  # fmt: skip


@pytest.mark.parametrize("price", [Decimal("NaN"), Decimal("1e14"), Decimal("1e40"), "a lot"])
def test_a_price_beyond_reason_is_left_out(price: Any) -> None:
    found = convert({"Id": 1, "Make": "Honda", "Year": 2020, "PurchasePrice": price}, {})
    assert found.fields["purchase_price"] is None
    assert found.conversions == [
        Conversion("PurchasePrice", None, None, "The app cannot store that amount.")
    ]


def test_a_vehicle_without_a_name_gets_its_number() -> None:
    found = convert({"Id": 7, "Make": None, "Model": "", "Year": 0}, {})
    assert found.fields["name"] == "Vehicle 7"
    assert [(c.field, c.after) for c in found.conversions] == [
        ("Model", "Vehicle 7"), ("Year", None),
    ]  # fmt: skip


@pytest.mark.parametrize(
    ("text", "day"),
    [
        ("2022-08-17", date(2022, 8, 17)),
        (" 2022-08-17T00:00:00 ", date(2022, 8, 17)),
        ("2022-08-17T23:30:00", None),  # Which day this was depends on the server.
        ("17/08/2022", None),
        ("08/09/2022", None),
        ("2022-17-08", None),
        ("2022-08-171", None),
        ("20220817", None),
        ("2565-08-17", None),  # The Buddhist calendar, as Thai servers write it.
    ],
)
def test_only_an_unmistakable_day_is_taken_as_it_is(text: str, day: date | None) -> None:
    assert day_of(text) == day


def test_missing_direct_user_requires_explicit_owner(people: tuple[User, User]) -> None:
    source = litedb()
    source.access.append((99999, 2))
    with pytest.raises(importing.Unresolved):
        bring(source)
    assert not Vehicle.objects.exists()
    bring(source, vehicles={1: "sari", 2: "budi"})
    assert stored()[2][:2] == ("budi", None)


def test_price_limit_applies_after_rounding_and_bad_year_is_reported() -> None:
    vehicle = {
        "Id": 1,
        "Make": "Honda",
        "Year": "unknown",
        "PurchasePrice": Decimal("99999999999999.999"),
        "SoldPrice": Decimal("99999999999999.9999"),
    }
    result = convert(vehicle, {})
    assert result.fields["purchase_price"] == vehicle["PurchasePrice"]
    assert result.fields["sale_price"] is None
    assert result.fields["year"] is None
    assert [change.field for change in result.conversions] == ["Year", "SoldPrice"]


def test_duplicate_legacy_username_cannot_resolve_a_grant(people: tuple[User, User]) -> None:
    source = litedb()
    source.people.append(Person(99999, "sari", False))
    with pytest.raises(ChoiceError, match="Several source users"):
        bring(source)
    assert not Vehicle.objects.exists()
