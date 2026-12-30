import json
import threading
from collections.abc import Callable
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from pathlib import Path
from typing import Any
from uuid import UUID, uuid4

import pytest
from django.db import IntegrityError, connection, transaction
from django.db.models import ProtectedError
from rest_framework.exceptions import NotFound, PermissionDenied

from apps.accounts.models import User
from apps.garages.models import Garage, Role
from apps.garages.services import ensure_personal_garage
from apps.records import services
from apps.records.distance import vehicle_distance
from apps.records.models import ReadingDetail, Record
from apps.vehicles.models import Vehicle
from apps.vehicles.services import set_archived

from .conftest import PASSWORD, Browser

pytestmark = pytest.mark.django_db

SignIn = Callable[[User], Browser]
EXAMPLES = json.loads(
    (Path(__file__).parents[2] / "fixtures" / "calculations" / "odometer_km.json").read_text()
)["examples"]


@pytest.fixture
def sign_in(new_browser: Callable[[], Browser]) -> SignIn:
    def enter(user: User) -> Browser:
        browser = new_browser()
        assert browser.login(user.username).status_code == 200
        return browser

    return enter


@pytest.fixture
def garage(sari: User) -> Garage:
    return ensure_personal_garage(sari)


@pytest.fixture
def vehicle(garage: Garage) -> Vehicle:
    return add_vehicle(garage, "XSR 155")


@pytest.fixture
def mine(sari: User, garage: Garage, sign_in: SignIn) -> Browser:
    return sign_in(sari)


@pytest.fixture
def budi(db: None) -> User:
    return User.objects.create_user("budi", PASSWORD)


def add_vehicle(garage: Garage, name: str) -> Vehicle:
    return Vehicle.objects.create(
        garage=garage, name=name, vehicle_class="motorcycle", powertrain="combustion"
    )


def timeline(garage: Garage) -> str:
    return f"garages/{garage.pk}/records/"


def readings(garage: Garage) -> str:
    return f"{timeline(garage)}readings/"


def reading(vehicle: Vehicle, **changes: Any) -> dict[str, Any]:
    return {
        "client_id": str(uuid4()),
        "vehicle_id": str(vehicle.pk),
        "occurred_at": "2026-12-29T07:05:00.125Z",
        "entered_value": "18742.5",
        "entered_unit": "km",
        "notes": "Before the Bandung trip",
        **changes,
    }


# Saving a reading


def test_a_reading_is_one_record_with_its_details(
    mine: Browser, garage: Garage, vehicle: Vehicle, sari: User
) -> None:
    body = reading(vehicle)
    response = mine.post(readings(garage), body)
    assert response.status_code == 201
    saved = response.json()
    record = Record.objects.get()
    assert saved == {
        "id": str(record.pk),
        "garage_id": str(garage.pk),
        "vehicle_id": str(vehicle.pk),
        "client_id": body["client_id"],
        "record_type": "reading",
        "fuel": None,
        "charging": None,
        "expense": None,
        "note": None,
        "occurred_at": "2026-12-29T07:05:00.125000Z",
        "description": "",
        "notes": "Before the Bandung trip",
        "total_amount": None,
        "currency": "",
        "author_id": str(sari.pk),
        "version": 1,
        "created_at": saved["created_at"],
        "updated_at": saved["updated_at"],
        "maintenance": None,
        "reading": {
            "entered_value": "18742.5",
            "entered_unit": "km",
            "odometer_km": "18742.5",
            "meter_change": "none",
            "meter_end_value": None,
        },
        "completes": None,
    }
    assert (record.author, record.garage, record.vehicle) == (sari, garage, vehicle)
    assert record.client_id == UUID(body["client_id"])
    assert record.deleted_at is None
    assert record.reading.odometer_km == Decimal("18742.5")
    assert mine.get(timeline(garage)).json() == {"records": [saved]}
    # A reading costs nothing, so the garage may still change its currency.
    garage.refresh_from_db()
    assert garage.currency_locked is False


@pytest.mark.parametrize("example", EXAMPLES, ids=lambda e: f"{e['value']}{e['unit']}")
def test_what_was_entered_is_kept_beside_exact_kilometres(
    mine: Browser, garage: Garage, vehicle: Vehicle, example: dict[str, str]
) -> None:
    body = reading(vehicle, entered_value=example["value"], entered_unit=example["unit"])
    saved = mine.post(readings(garage), body).json()["reading"]
    assert Decimal(saved["entered_value"]) == Decimal(example["value"])
    assert saved["entered_unit"] == example["unit"]
    assert saved["odometer_km"] == example["km"]
    detail = ReadingDetail.objects.get()
    assert (detail.entered_value, detail.odometer_km) == (
        Decimal(example["value"]),
        Decimal(example["km"]),
    )


def test_a_note_is_optional(mine: Browser, garage: Garage, vehicle: Vehicle) -> None:
    body = reading(vehicle)
    del body["notes"]
    assert mine.post(readings(garage), body).json()["notes"] == ""


@pytest.mark.parametrize(
    ("change", "field"),
    [
        ({"entered_value": "-0.1"}, "entered_value"),
        ({"entered_value": "-1"}, "entered_value"),
        ({"entered_value": "10000000"}, "entered_value"),
        ({"entered_value": "18742.55"}, "entered_value"),
        ({"entered_value": "NaN"}, "entered_value"),
        ({"entered_value": "Infinity"}, "entered_value"),
        ({"entered_value": "18,742"}, "entered_value"),
        ({"entered_value": ""}, "entered_value"),
        ({"entered_value": None}, "entered_value"),
        ({"entered_unit": "m"}, "entered_unit"),
        ({"entered_unit": None}, "entered_unit"),
        ({"occurred_at": "2026-02-30T00:00:00Z"}, "occurred_at"),
        ({"occurred_at": None}, "occurred_at"),
        ({"client_id": "again"}, "client_id"),
        ({"client_id": None}, "client_id"),
        ({"vehicle_id": "a"}, "vehicle_id"),
        ({"notes": "x" * 5001}, "notes"),
        ({"notes": "a\x00b"}, "notes"),
    ],
)
def test_unusable_readings_are_refused_and_named(
    mine: Browser, garage: Garage, vehicle: Vehicle, change: dict[str, Any], field: str
) -> None:
    response = mine.post(readings(garage), reading(vehicle, **change))
    assert response.status_code == 400
    assert response.json()["code"] == "invalid"
    assert list(response.json()["field_errors"]) == [field]
    assert not Record.objects.exists()


@pytest.mark.parametrize(
    "missing", ["client_id", "vehicle_id", "occurred_at", "entered_value", "entered_unit"]
)
def test_everything_but_the_note_is_required(
    mine: Browser, garage: Garage, vehicle: Vehicle, missing: str
) -> None:
    body = reading(vehicle)
    del body[missing]
    response = mine.post(readings(garage), body)
    assert response.status_code == 400
    assert list(response.json()["field_errors"]) == [missing]


def test_a_record_never_stays_without_its_details(
    garage: Garage, vehicle: Vehicle, sari: User, monkeypatch: pytest.MonkeyPatch
) -> None:
    def fail(**_: object) -> None:
        raise RuntimeError("the second insert failed")

    monkeypatch.setattr(ReadingDetail.objects, "create", fail)
    with pytest.raises(RuntimeError):
        save(garage, sari, vehicle)
    assert not Record.objects.exists()


# Sending it again


def test_repeating_a_reading_returns_the_first_one(
    mine: Browser, garage: Garage, vehicle: Vehicle
) -> None:
    body = reading(vehicle)
    first = mine.post(readings(garage), body)
    # The same moment, number and text, written differently.
    again = {
        **body,
        "occurred_at": "2026-12-29T14:05:00.125+07:00",
        "entered_value": 18742.5,
        "notes": " Before the Bandung trip ",
    }
    for repeat in (body, again, body):
        second = mine.post(readings(garage), repeat)
        assert (first.status_code, second.status_code) == (201, 200)
        assert second.json() == first.json()
    assert Record.objects.count() == ReadingDetail.objects.count() == 1


@pytest.mark.parametrize(
    "change",
    [
        {"entered_value": "18742.6"},
        {"entered_unit": "mi"},
        {"occurred_at": "2026-12-29T07:05:00.126Z"},
        {"notes": ""},
        {"vehicle_id": "other"},
        {"vehicle_id": "unknown"},
    ],
)
def test_the_same_id_with_different_content_is_a_conflict(
    mine: Browser, garage: Garage, vehicle: Vehicle, change: dict[str, str]
) -> None:
    other = add_vehicle(garage, "Avanza")
    vehicles = {"other": str(other.pk), "unknown": str(uuid4())}
    change = {name: vehicles.get(value, value) for name, value in change.items()}
    body = reading(vehicle)
    first = mine.post(readings(garage), body).json()
    response = mine.post(readings(garage), {**body, **change})
    assert (response.status_code, response.json()["code"]) == (409, "conflict")
    assert mine.get(timeline(garage)).json() == {"records": [first]}


def test_a_client_id_reveals_nothing_about_another_garage(
    mine: Browser, garage: Garage, vehicle: Vehicle, budi: User, sign_in: SignIn
) -> None:
    body = reading(vehicle)
    mine.post(readings(garage), body)
    theirs = ensure_personal_garage(budi)
    other = add_vehicle(theirs, "Vario")
    response = sign_in(budi).post(readings(theirs), {**body, "vehicle_id": str(other.pk)})
    assert response.status_code == 201
    assert Record.objects.count() == 2


def test_an_accepted_reading_stays_accepted_after_the_vehicle_is_archived(
    mine: Browser, garage: Garage, vehicle: Vehicle, sari: User
) -> None:
    body = reading(vehicle)
    first = mine.post(readings(garage), body)
    set_archived(vehicle, actor=sari, archived=True)
    # The answer to the first request was lost, so the device sends it again.
    second = mine.post(readings(garage), body)
    assert (second.status_code, second.json()) == (200, first.json())


def save(garage: Garage, actor: User, vehicle: Vehicle, **changes: Any) -> tuple[Record, bool]:
    return services.create_reading(
        garage,
        actor=actor,
        **{
            "vehicle_id": vehicle.pk,
            "client_id": uuid4(),
            "occurred_at": datetime(2026, 12, 29, 7, 5, tzinfo=UTC),
            "entered_value": Decimal("18742"),
            "entered_unit": "km",
            **changes,
        },
    )


def at_once(calls: list[Callable[[], Any]]) -> list[Any]:
    """Run every call in its own thread and connection. Errors come back as results."""
    barrier = threading.Barrier(len(calls))
    results: list[Any] = []

    def run(call: Callable[[], Any]) -> None:
        try:
            barrier.wait(timeout=10)
            results.append(call())
        except Exception as error:
            results.append(error)
        finally:
            connection.close()

    threads = [threading.Thread(target=run, args=(call,)) for call in calls]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    return results


@pytest.mark.django_db(transaction=True)
def test_simultaneous_retries_make_one_record(garage: Garage, vehicle: Vehicle, sari: User) -> None:
    client_id = uuid4()
    results = at_once([lambda: save(garage, sari, vehicle, client_id=client_id)] * 8)
    record = Record.objects.get()
    assert [saved for saved, _ in results] == [record] * 8
    assert sorted(created for _, created in results) == [False] * 7 + [True]
    assert ReadingDetail.objects.count() == 1


@pytest.mark.django_db(transaction=True)
def test_simultaneous_conflicts_keep_one_record(garage: Garage, sari: User) -> None:
    """Different vehicles hold different locks, so here the database decides."""
    vehicles = [add_vehicle(garage, f"Vehicle {number}") for number in range(6)]
    client_id = uuid4()
    results = at_once(
        [lambda v=v: save(garage, sari, v, client_id=client_id) for v in vehicles]  # type: ignore[misc]
    )
    made = [result for result in results if isinstance(result, tuple)]
    assert [created for _, created in made] == [True]
    refusals = [result for result in results if not isinstance(result, tuple)]
    assert [type(error) for error in refusals] == [services.SubmissionConflict] * 5
    assert Record.objects.get() == made[0][0]


@pytest.mark.django_db(transaction=True)
def test_archiving_at_the_same_moment_never_splits_the_outcome(
    garage: Garage, vehicle: Vehicle, sari: User
) -> None:
    results = at_once(
        [
            lambda: save(garage, sari, vehicle),
            lambda: set_archived(vehicle, actor=sari, archived=True),
        ]
    )
    error = next((result for result in results if isinstance(result, Exception)), None)
    assert error is None or isinstance(error, services.VehicleArchived)
    assert Record.objects.count() == (0 if error else 1)


# Vehicles and access


def test_an_archived_vehicle_takes_no_new_records_but_keeps_its_own(
    mine: Browser, garage: Garage, vehicle: Vehicle, sari: User
) -> None:
    kept = mine.post(readings(garage), reading(vehicle)).json()
    set_archived(vehicle, actor=sari, archived=True)
    response = mine.post(readings(garage), reading(vehicle))
    assert (response.status_code, response.json()["code"]) == (409, "vehicle_archived")
    assert mine.get(timeline(garage)).json() == {"records": [kept]}
    set_archived(vehicle, actor=sari, archived=False)
    assert mine.post(readings(garage), reading(vehicle)).status_code == 201


def test_a_vehicle_from_elsewhere_is_not_found(mine: Browser, garage: Garage, budi: User) -> None:
    theirs = add_vehicle(ensure_personal_garage(budi), "Vario")
    unknown = Vehicle(pk=uuid4())
    for vehicle in (theirs, unknown):
        response = mine.post(readings(garage), reading(vehicle))
        assert (response.status_code, response.json()["code"]) == (404, "not_found")
    assert not Record.objects.exists()


@pytest.mark.parametrize("create", [User.objects.create_user, User.objects.create_superuser])
def test_strangers_and_administrators_cannot_tell_records_exist(
    garage: Garage, vehicle: Vehicle, sari: User, sign_in: SignIn, create: Callable[..., User]
) -> None:
    save(garage, sari, vehicle)
    outsider = sign_in(create("outsider", PASSWORD))
    nowhere = Garage(pk=uuid4())
    calls: list[Callable[[Garage], Any]] = [
        lambda g: outsider.get(timeline(g)),
        lambda g: outsider.get(f"{timeline(g)}?vehicle_id={vehicle.pk}"),
        lambda g: outsider.get(f"{timeline(g)}summary/"),
        lambda g: outsider.post(readings(g), reading(vehicle)),
        lambda g: outsider.post(readings(g), {}),
    ]
    for call in calls:
        real, missing = call(garage), call(nowhere)
        assert (real.status_code, real.json()) == (missing.status_code, missing.json())
        assert real.status_code == 404
    assert Record.objects.count() == 1


def test_members_add_records_and_viewers_only_read(
    garage: Garage, vehicle: Vehicle, sari: User, budi: User, sign_in: SignIn
) -> None:
    membership = garage.memberships.create(user=budi, role=Role.MEMBER)
    browser = sign_in(budi)
    response = browser.post(readings(garage), reading(vehicle))
    assert (response.status_code, response.json()["author_id"]) == (201, str(budi.pk))

    membership.role = Role.VIEWER
    membership.save()
    refusal = browser.post(readings(garage), reading(vehicle))
    assert (refusal.status_code, refusal.json()["code"]) == (403, "permission_denied")
    assert len(browser.get(timeline(garage)).json()["records"]) == 1
    with pytest.raises(PermissionDenied):
        save(garage, budi, vehicle)
    assert Record.objects.count() == 1


def test_anonymous_requests_are_refused(garage: Garage, vehicle: Vehicle, browser: Browser) -> None:
    browser.session()
    for response in (
        browser.get(timeline(garage)),
        browser.get(f"{timeline(garage)}summary/"),
        browser.post(readings(garage), reading(vehicle)),
    ):
        assert (response.status_code, response.json()["code"]) == (401, "not_authenticated")
    assert not Record.objects.exists()


def test_a_reading_without_the_csrf_token_is_refused(
    mine: Browser, garage: Garage, vehicle: Vehicle
) -> None:
    mine.token = ""
    response = mine.post(readings(garage), reading(vehicle))
    assert (response.status_code, response.json()["code"]) == (403, "csrf_failed")
    assert not Record.objects.exists()


def test_only_a_reading_can_be_written(
    mine: Browser, garage: Garage, vehicle: Vehicle, sari: User, budi: User
) -> None:
    body = reading(
        vehicle,
        id=str(uuid4()),
        author_id=str(budi.pk),
        record_type="fuel",
        total_amount="5",
        currency="USD",
        version=9,
        odometer_km="1",
        deleted_at="2026-12-29T00:00:00Z",
    )
    saved = mine.post(readings(garage), body).json()
    assert saved["id"] != body["id"]
    assert (saved["author_id"], saved["record_type"]) == (str(sari.pk), "reading")
    assert (saved["total_amount"], saved["currency"], saved["version"]) == (None, "", 1)
    assert saved["reading"]["odometer_km"] == "18742.5"
    assert Record.objects.get().deleted_at is None


# The timeline


def test_the_timeline_is_newest_first_and_can_follow_one_vehicle(
    mine: Browser, garage: Garage, vehicle: Vehicle, sari: User, budi: User
) -> None:
    other = add_vehicle(garage, "Avanza")
    noon = datetime(2026, 12, 29, 12, tzinfo=UTC)
    for days, target in ((3, vehicle), (0, vehicle), (2, other), (1, vehicle), (1, other)):
        save(garage, sari, target, occurred_at=noon - timedelta(days=days))
    theirs = ensure_personal_garage(budi)
    save(theirs, budi, add_vehicle(theirs, "Vario"), occurred_at=noon)
    removed, _ = save(garage, sari, vehicle, occurred_at=noon)
    Record.objects.filter(pk=removed.pk).update(deleted_at=noon)

    found = mine.get(timeline(garage)).json()["records"]
    keys = [(record["occurred_at"], record["id"]) for record in found]
    assert len(found) == 5
    assert keys == sorted(keys, reverse=True)

    only = mine.get(f"{timeline(garage)}?vehicle_id={other.pk}").json()["records"]
    assert only == [record for record in found if record["vehicle_id"] == str(other.pk)]
    assert len(only) == 2
    assert mine.get(f"{timeline(garage)}?vehicle_id={uuid4()}").json() == {"records": []}
    refusal = mine.get(f"{timeline(garage)}?vehicle_id=other")
    assert (refusal.status_code, list(refusal.json()["field_errors"])) == (400, ["vehicle_id"])


def test_the_timeline_takes_the_same_queries_however_long(
    mine: Browser,
    garage: Garage,
    vehicle: Vehicle,
    sari: User,
    django_assert_num_queries: Callable[[int], Any],
) -> None:
    save(garage, sari, vehicle)
    with django_assert_num_queries(6):  # Session twice, account, garage, records, completions.
        mine.get(timeline(garage))
    for _ in range(5):
        save(garage, sari, vehicle)
    with django_assert_num_queries(6):
        mine.get(timeline(garage))


def test_active_records_leave_out_archived_vehicles(
    mine: Browser, garage: Garage, vehicle: Vehicle, sari: User
) -> None:
    sold = add_vehicle(garage, "Vario 125")
    kept, _ = save(garage, sari, vehicle)
    old, _ = save(garage, sari, sold)
    set_archived(sold, actor=sari, archived=True)

    def ids(query: str) -> set[str]:
        return {record["id"] for record in mine.get(timeline(garage) + query).json()["records"]}

    assert ids("") == ids("?active_only=false") == {str(kept.pk), str(old.pk)}
    assert ids("?active_only=true") == {str(kept.pk)}
    assert ids(f"?vehicle_id={sold.pk}") == {str(old.pk)}


def test_the_summary_counts_months_where_the_owner_lives(
    mine: Browser, garage: Garage, vehicle: Vehicle, sari: User, budi: User
) -> None:
    sold = add_vehicle(garage, "Vario 125")
    # Already December in Jakarta, seven hours ahead.
    evening = datetime(2026, 11, 30, 18, tzinfo=UTC)
    for target, at in ((vehicle, evening), (vehicle, evening + timedelta(days=3)), (sold, evening)):
        save(garage, sari, target, occurred_at=at)
    removed, _ = save(garage, sari, sold, occurred_at=evening)
    Record.objects.filter(pk=removed.pk).update(deleted_at=evening)
    set_archived(sold, actor=sari, archived=True)
    theirs = ensure_personal_garage(budi)
    save(theirs, budi, add_vehicle(theirs, "Avanza"), occurred_at=evening)

    def months(zone: str) -> tuple[str, dict[tuple[str, str], int]]:
        answer = mine.get(f"{timeline(garage)}summary/{zone}").json()
        assert datetime.fromisoformat(answer["as_of"]) <= datetime.now(UTC)
        found = {
            (entry["vehicle_id"], entry["month"]): entry["records"] for entry in answer["months"]
        }
        return answer["time_zone"], found

    mine_, sold_ = str(vehicle.pk), str(sold.pk)
    assert months("?time_zone=Asia/Jakarta") == (
        "Asia/Jakarta",
        {(mine_, "2026-12"): 2, (sold_, "2026-12"): 1},
    )
    in_utc = {(mine_, "2026-11"): 1, (mine_, "2026-12"): 1, (sold_, "2026-11"): 1}
    # Nothing a browser calls its zone may stop it from syncing.
    for zone in (
        "",
        "?time_zone=Mars/Olympus",
        "?time_zone=America",
        "?time_zone=../../etc/passwd",
    ):
        assert months(zone) == ("UTC", in_utc)


def test_an_empty_garage_has_an_empty_summary(mine: Browser, garage: Garage) -> None:
    assert mine.get(f"{timeline(garage)}summary/").json()["months"] == []


# What the database itself refuses


@pytest.mark.parametrize(
    ("change", "constraint"),
    [
        ({"record_type": "gossip"}, "records_known_type"),
        ({"total_amount": Decimal("-0.001"), "currency": "IDR"}, "records_amount_not_negative"),
        ({"total_amount": Decimal("1")}, "records_amount_has_currency"),
        ({"total_amount": Decimal("1"), "currency": "idr"}, "records_amount_has_currency"),
        ({"currency": "IDR"}, "records_amount_has_currency"),
    ],
)
def test_the_database_refuses_impossible_records(
    garage: Garage, vehicle: Vehicle, sari: User, change: dict[str, Any], constraint: str
) -> None:
    record, _ = save(garage, sari, vehicle)
    with pytest.raises(IntegrityError, match=constraint), transaction.atomic():
        Record.objects.filter(pk=record.pk).update(**change)


@pytest.mark.parametrize(
    ("change", "constraint"),
    [
        ({"entered_value": Decimal("-0.1")}, "records_reading_not_negative"),
        ({"odometer_km": Decimal("-0.1")}, "records_reading_km_not_negative"),
        ({"entered_unit": "m"}, "records_reading_known_unit"),
    ],
)
def test_the_database_refuses_impossible_readings(
    garage: Garage, vehicle: Vehicle, sari: User, change: dict[str, Any], constraint: str
) -> None:
    save(garage, sari, vehicle)
    with pytest.raises(IntegrityError, match=constraint), transaction.atomic():
        ReadingDetail.objects.update(**change)


def test_the_database_keeps_one_record_per_client_id(
    garage: Garage, vehicle: Vehicle, sari: User
) -> None:
    first, _ = save(garage, sari, vehicle)
    second, _ = save(garage, sari, vehicle)
    with pytest.raises(IntegrityError, match="records_one_per_client_id"), transaction.atomic():
        Record.objects.filter(pk=second.pk).update(client_id=first.client_id)


def test_history_protects_what_it_belongs_to(
    garage: Garage, vehicle: Vehicle, sari: User, budi: User
) -> None:
    garage.memberships.create(user=budi, role=Role.MEMBER)
    save(garage, budi, vehicle)
    with pytest.raises(ProtectedError):
        vehicle.delete()
    garage.memberships.filter(user=budi).delete()
    with pytest.raises(ProtectedError):
        budi.delete()


def test_an_unknown_unit_or_vehicle_reaches_no_table(
    garage: Garage, vehicle: Vehicle, sari: User
) -> None:
    with pytest.raises(ValueError, match="furlong"):
        save(garage, sari, vehicle, entered_unit="furlong")
    with pytest.raises(NotFound):
        save(garage, sari, vehicle, vehicle_id=uuid4())
    assert not Record.objects.exists()


# Vehicle distance and meter changes


def distance(garage: Garage, vehicle: Vehicle) -> str:
    return f"garages/{garage.pk}/vehicles/{vehicle.pk}/distance/"


def day(number: int) -> str:
    return f"2026-12-{number:02}T07:05:00Z"


def test_a_replacement_backdated_between_readings_repairs_the_distance(
    mine: Browser,
    garage: Garage,
    vehicle: Vehicle,
) -> None:
    def add(on: int, value: str, **changes: Any) -> dict[str, Any]:
        body = reading(vehicle, occurred_at=day(on), entered_value=value, **changes)
        response = mine.post(readings(garage), body)
        assert response.status_code == 201
        saved: dict[str, Any] = response.json()
        return saved

    assert mine.get(distance(garage, vehicle)).json() == {
        "distance_km": None,
        "complete": True,
        "readings": [],
    }
    first, second, fallen = add(1, "48204"), add(5, "48612"), add(20, "312")
    broken = mine.get(distance(garage, vehicle)).json()
    assert broken == {
        "distance_km": "48612.0",
        "complete": False,
        "readings": [
            {
                "client_id": first["client_id"],
                "trip_km": None,
                "distance_km": "48204.0",
                "problem": "none",
            },
            {
                "client_id": second["client_id"],
                "trip_km": "408.0",
                "distance_km": "48612.0",
                "problem": "none",
            },
            {
                "client_id": fallen["client_id"],
                "trip_km": None,
                "distance_km": "48612.0",
                "problem": "unexplained_drop",
            },
        ],
    }
    change = add(10, "0", meter_change="replacement", meter_end_value="48700")
    assert change["reading"]["meter_change"] == "replacement"
    assert change["reading"]["meter_end_value"] == "48700.0"
    repaired = mine.get(distance(garage, vehicle)).json()
    assert (repaired["distance_km"], repaired["complete"]) == ("49012.0", True)
    assert [row["trip_km"] for row in repaired["readings"]] == [None, "408.0", "88.0", "312.0"]
    # What was recorded stays as it was entered.
    stored = ReadingDetail.objects.order_by("record__occurred_at")
    assert [detail.odometer_km for detail in stored] == [48204, 48612, 0, 312]


def test_miles_are_rounded_once_at_the_end(
    mine: Browser,
    garage: Garage,
    vehicle: Vehicle,
    sari: User,
) -> None:
    for number, value in enumerate(["100.3", "101.3", "102.3"], start=1):
        at = datetime(2026, 12, number, tzinfo=UTC)
        save(
            garage,
            sari,
            vehicle,
            occurred_at=at,
            entered_value=Decimal(value),
            entered_unit="mi",
        )
    found = mine.get(distance(garage, vehicle)).json()
    # 1.609344 km each. The readings themselves, rounded first, would be 1.6 and 1.6 or 1.7 apart.
    assert [row["trip_km"] for row in found["readings"]] == [None, "1.6", "1.6"]
    assert found["distance_km"] == "164.6"


def test_deleted_readings_and_other_vehicles_do_not_count(
    garage: Garage,
    vehicle: Vehicle,
    sari: User,
) -> None:
    save(garage, sari, vehicle, entered_value=Decimal(100))
    save(garage, sari, add_vehicle(garage, "Avanza"), entered_value=Decimal(5))
    gone, _ = save(garage, sari, vehicle, entered_value=Decimal(900))
    Record.objects.filter(pk=gone.pk).update(deleted_at=datetime(2026, 1, 1, tzinfo=UTC))
    assert vehicle_distance(vehicle).distance_km == 100


def test_readings_are_ordered_as_finely_as_devices_keep_them(
    garage: Garage,
    vehicle: Vehicle,
    sari: User,
) -> None:
    at = datetime(2026, 12, 29, 7, 5, 0, 125_100, tzinfo=UTC)
    save(garage, sari, vehicle, occurred_at=at, entered_value=Decimal(200))
    later = at.replace(microsecond=125_900)
    save(garage, sari, vehicle, occurred_at=later, entered_value=Decimal(100))
    result = vehicle_distance(vehicle)
    assert result.complete
    assert [row.reading.km for row in result.readings] == [100, 200]


def test_distance_takes_one_query_however_long(
    garage: Garage,
    vehicle: Vehicle,
    sari: User,
    django_assert_num_queries: Callable[[int], Any],
) -> None:
    for value in range(5):
        save(garage, sari, vehicle, entered_value=Decimal(value))
    with django_assert_num_queries(1):
        assert vehicle_distance(vehicle).distance_km == 4


@pytest.mark.parametrize("create", [User.objects.create_user, User.objects.create_superuser])
def test_strangers_and_administrators_learn_nothing(
    garage: Garage,
    vehicle: Vehicle,
    sari: User,
    sign_in: SignIn,
    create: Callable[..., User],
    browser: Browser,
) -> None:
    save(garage, sari, vehicle)
    outsider_account = create("outsider", PASSWORD)
    own = ensure_personal_garage(outsider_account)
    outsider = sign_in(outsider_account)
    for place in (garage, own, Garage(pk=uuid4())):
        response = outsider.get(distance(place, vehicle))
        assert (response.status_code, response.json()["code"]) == (404, "not_found")
    browser.session()
    assert browser.get(distance(garage, vehicle)).status_code == 401


# What a change needs


@pytest.mark.parametrize(
    ("change", "field"),
    [
        ({"meter_end_value": "5"}, "meter_end_value"),
        ({"meter_change": "none", "meter_end_value": "5"}, "meter_end_value"),
        ({"meter_change": "rollover"}, "meter_end_value"),
        ({"meter_change": "rollover", "meter_end_value": None}, "meter_end_value"),
        ({"meter_change": "rollover", "meter_end_value": "18742.5"}, "meter_end_value"),
        ({"meter_change": "rollover", "meter_end_value": "10000000.1"}, "meter_end_value"),
        ({"meter_change": "replacement", "meter_end_value": "-1"}, "meter_end_value"),
        ({"meter_change": "replacement", "meter_end_value": "1.25"}, "meter_end_value"),
        ({"meter_change": "reset"}, "meter_change"),
        ({"meter_change": None}, "meter_change"),
    ],
)
def test_impossible_changes_are_refused_and_named(
    mine: Browser,
    garage: Garage,
    vehicle: Vehicle,
    change: dict[str, Any],
    field: str,
) -> None:
    response = mine.post(readings(garage), reading(vehicle, **change))
    assert response.status_code == 400
    assert list(response.json()["field_errors"]) == [field]
    assert not Record.objects.exists()


def test_a_repeated_change_is_the_same_record_and_another_change_a_conflict(
    mine: Browser,
    garage: Garage,
    vehicle: Vehicle,
) -> None:
    body = reading(vehicle, meter_change="rollover", meter_end_value="100000", entered_value="40")
    first = mine.post(readings(garage), body)
    second = mine.post(readings(garage), {**body, "meter_end_value": 100000.0})
    assert (first.status_code, second.status_code) == (201, 200)
    assert second.json() == first.json()
    for other in (
        {"meter_end_value": "1000000"},
        {"meter_change": "replacement"},
        {"meter_change": "none", "meter_end_value": None},
    ):
        response = mine.post(readings(garage), {**body, **other})
        assert (response.status_code, response.json()["code"]) == (409, "conflict")
    assert Record.objects.count() == 1


@pytest.mark.parametrize(
    "change",
    [
        {"meter_change": "reset"},
        {"meter_end_value": Decimal(5)},
        {"meter_change": "rollover"},
        {"meter_change": "rollover", "meter_end_value": Decimal(18742)},
        {"meter_change": "replacement", "meter_end_value": Decimal(-1)},
    ],
)
def test_the_database_refuses_impossible_changes(
    garage: Garage,
    vehicle: Vehicle,
    sari: User,
    change: dict[str, Any],
) -> None:
    record, _ = save(garage, sari, vehicle)
    refusal = pytest.raises(IntegrityError, match="records_reading_possible_change")
    with refusal, transaction.atomic():
        ReadingDetail.objects.filter(record=record).update(**change)
