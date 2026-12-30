from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from typing import Any
from uuid import uuid4

import pytest
from django.db import IntegrityError, connection, transaction

from apps.accounts.models import User
from apps.care.models import Reminder
from apps.care.services import complete_reminder, create_reminder
from apps.garages.models import Garage, Role
from apps.garages.services import ensure_personal_garage
from apps.records.models import Record
from apps.vehicles.models import Vehicle
from apps.vehicles.services import set_archived

from .conftest import PASSWORD, Browser
from .test_corrections import replace
from .test_records import add_vehicle, reading, readings

pytestmark = pytest.mark.django_db


@pytest.fixture
def garage(sari: User) -> Garage:
    return ensure_personal_garage(sari)


@pytest.fixture
def xsr(garage: Garage) -> Vehicle:
    return add_vehicle(garage, "XSR 155")


@pytest.fixture
def mine(browser: Browser, sari: User) -> Browser:
    assert browser.login(sari.username).status_code == 200
    return browser


def care(garage: Garage) -> str:
    return f"garages/{garage.pk}/reminders/"


def reminder(vehicle: Vehicle, **changes: Any) -> dict[str, Any]:
    return {
        "client_id": str(uuid4()),
        "vehicle_id": str(vehicle.pk),
        "title": "Oil change",
        "notes": "Bring the old filter",
        "due_date": "2027-01-15",
        "due_odometer": {"entered_value": "18800", "entered_unit": "km"},
        **changes,
    }


def open_ones(browser: Browser, garage: Garage) -> list[str]:
    return [row["title"] for row in browser.get(care(garage)).json()["reminders"]]


def act(browser: Browser, garage: Garage, row: Any, action: str, body: Any = None) -> Any:
    return browser.post(f"{care(garage)}{row['id']}/{action}/?version={row['version']}", body)


def one(garage: Garage, row: Any) -> str:
    return f"{care(garage)}{row['id']}/?version={row['version']}"


def test_reminders_and_planned_work_are_saved_once(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    body = reminder(xsr, due_odometer={"entered_value": "100", "entered_unit": "mi"})
    saved = mine.post(care(garage), body)
    assert saved.status_code == 201
    due = saved.json()["due_odometer"]
    assert (due["entered_value"], due["entered_unit"], due["odometer_km"]) == (
        "100.0",
        "mi",
        "160.9",
    )
    again = mine.post(care(garage), body)
    assert (again.status_code, again.json()) == (200, saved.json())
    for change in ({"title": "Tires"}, {"due_date": None}, {"due_odometer": None}):
        refused = mine.post(care(garage), body | change)
        assert (refused.status_code, refused.json()["code"]) == (409, "conflict")

    planned = {"client_id": str(uuid4()), "vehicle_id": str(xsr.pk), "title": " Brake squeal "}
    answer = mine.post(care(garage), planned).json()
    assert (answer["title"], answer["due_date"], answer["due_odometer"]) == (
        "Brake squeal",
        None,
        None,
    )
    assert open_ones(mine, garage) == ["Oil change", "Brake squeal"]


@pytest.mark.parametrize(
    "change",
    [
        {"title": "  "},
        {"title": "x" * 201},
        {"due_date": "tomorrow"},
        {"due_odometer": {"entered_value": "-1", "entered_unit": "km"}},
        {"due_odometer": {"entered_value": "10000000", "entered_unit": "km"}},
        {"due_odometer": {"entered_value": "10"}},
    ],
)
def test_impossible_reminders_are_refused(
    mine: Browser, garage: Garage, xsr: Vehicle, change: dict[str, Any]
) -> None:
    answer = mine.post(care(garage), reminder(xsr, **change))
    assert (answer.status_code, answer.json()["code"]) == (400, "invalid")
    assert not Reminder.objects.exists()


def test_done_adds_no_record_and_no_spending(mine: Browser, garage: Garage, xsr: Vehicle) -> None:
    assert mine.post(readings(garage), reading(xsr)).status_code == 201
    history = mine.get(f"garages/{garage.pk}/records/").json()
    summary = mine.get(f"garages/{garage.pk}/records/summary/").json()["months"]
    row = mine.post(care(garage), reminder(xsr)).json()

    done = act(mine, garage, row, "complete")
    assert done.status_code == 200
    assert done.json()["completed_at"] is not None
    assert open_ones(mine, garage) == []
    # The answer may be lost, and another device may still show it.
    assert act(mine, garage, row, "complete").json() == done.json()
    for late in (
        act(mine, garage, done.json(), "snooze", {"until": None}),
        replace(mine, one(garage, done.json()), {"title": "Other"}),
        mine.delete(one(garage, done.json())),
    ):
        assert late.status_code == 404

    assert mine.get(f"garages/{garage.pk}/records/").json() == history
    assert mine.get(f"garages/{garage.pk}/records/summary/").json()["months"] == summary
    garage.refresh_from_db()
    assert not garage.currency_locked


def test_snoozing_keeps_what_makes_it_due(mine: Browser, garage: Garage, xsr: Vehicle) -> None:
    row = mine.post(care(garage), reminder(xsr)).json()
    snoozed = act(mine, garage, row, "snooze", {"until": "2027-01-20"}).json()
    assert snoozed["snoozed_until"] == "2027-01-20"
    kept = ("title", "notes", "due_date", "due_odometer", "completed_at")
    assert [snoozed[name] for name in kept] == [row[name] for name in kept]
    # The device that saw the version before learns that it changed.
    stale = act(mine, garage, row, "snooze", {"until": "2027-02-01"})
    assert (stale.status_code, stale.json()["code"]) == (409, "stale_reminder")
    ended = act(mine, garage, snoozed, "snooze", {"until": None}).json()
    assert ended["snoozed_until"] is None

    planned = mine.post(care(garage), reminder(xsr, due_date=None, due_odometer=None)).json()
    assert act(mine, garage, planned, "snooze", {"until": "2027-01-20"}).status_code == 400


def test_rescheduling_moves_the_target_and_ends_a_snooze(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    row = mine.post(care(garage), reminder(xsr)).json()
    row = act(mine, garage, row, "snooze", {"until": "2027-01-10"}).json()
    body = {name: row[name] for name in ("notes", "due_date")}
    body["due_odometer"] = {"entered_value": "18800", "entered_unit": "km"}
    renamed = replace(mine, one(garage, row), {**body, "title": "Oil and filter"}).json()
    assert renamed["snoozed_until"] == "2027-01-10"
    assert renamed["due_odometer"] == row["due_odometer"]  # Still the odometer it was set for.

    moved = replace(mine, one(garage, renamed), {**body, "title": "Oil", "due_date": "2027-03-01"})
    assert (moved.json()["due_date"], moved.json()["snoozed_until"]) == ("2027-03-01", None)
    assert replace(mine, one(garage, renamed), {**body, "title": "Oil"}).status_code == 409
    farther = {
        **body,
        "title": "Oil",
        "due_odometer": {"entered_value": "19000", "entered_unit": "km"},
    }
    later = replace(mine, one(garage, moved.json()), farther).json()
    assert later["due_odometer"]["set_at"] > row["due_odometer"]["set_at"]
    planned = replace(mine, one(garage, later), {"title": "Oil"}).json()
    assert (planned["due_date"], planned["due_odometer"], planned["notes"]) == (None, None, "")
    assert mine.delete(one(garage, planned)).status_code == 204
    assert mine.delete(one(garage, planned)).status_code == 404
    assert open_ones(mine, garage) == []


def test_archived_vehicles_have_no_reminders_until_restored(
    mine: Browser, garage: Garage, sari: User, xsr: Vehicle
) -> None:
    row = mine.post(care(garage), reminder(xsr)).json()
    set_archived(xsr, actor=sari, archived=True)
    assert open_ones(mine, garage) == []
    for refused in (
        mine.post(care(garage), reminder(xsr)),
        act(mine, garage, row, "complete"),
        act(mine, garage, row, "snooze", {"until": "2027-01-20"}),
        replace(mine, one(garage, row), {"title": "Other"}),
        mine.delete(one(garage, row)),
    ):
        assert (refused.status_code, refused.json()["code"]) == (409, "vehicle_archived")
    set_archived(xsr, actor=sari, archived=False)
    assert mine.get(care(garage)).json()["reminders"] == [row]


def test_nobody_reaches_another_garage(
    mine: Browser, garage: Garage, xsr: Vehicle, new_browser: Callable[[], Browser]
) -> None:
    row = mine.post(care(garage), reminder(xsr)).json()
    # An administrator runs the installation and still sees no garage but their own.
    budi = User.objects.create_superuser("budi", PASSWORD)
    theirs = ensure_personal_garage(budi)
    vario = add_vehicle(theirs, "Vario")
    other = new_browser()
    other.login("budi")
    for target in (garage, theirs):  # By the garage's own address, and through their own garage.
        attempts = [
            act(other, target, row, "complete"),
            act(other, target, row, "snooze", {"until": "2027-01-20"}),
            replace(other, one(target, row), {"title": "Mine now"}),
            other.delete(one(target, row)),
            other.post(care(target), reminder(xsr)),
        ]
        assert [answer.status_code for answer in attempts] == [404] * 5
    assert other.get(care(garage)).status_code == 404
    assert open_ones(other, theirs) == []
    assert mine.post(care(garage), reminder(vario)).status_code == 404
    assert mine.get(care(garage)).json()["reminders"] == [row]

    unsigned = new_browser()
    unsigned.session()
    assert unsigned.get(care(garage)).status_code == 401
    assert act(unsigned, garage, row, "complete").status_code == 401


def test_viewers_only_read(mine: Browser, garage: Garage, sari: User, xsr: Vehicle) -> None:
    row = mine.post(care(garage), reminder(xsr)).json()
    garage.memberships.filter(user=sari).update(role=Role.VIEWER)
    for refused in (
        mine.post(care(garage), reminder(xsr)),
        act(mine, garage, row, "complete"),
        act(mine, garage, row, "snooze", {"until": None}),
        replace(mine, one(garage, row), {"title": "Other"}),
        mine.delete(one(garage, row)),
    ):
        assert refused.status_code == 403
    assert mine.get(care(garage)).json()["reminders"] == [row]


def test_the_feed_says_when_to_fetch_reminders(
    mine: Browser, garage: Garage, sari: User, xsr: Vehicle
) -> None:
    url = f"garages/{garage.pk}/changes/"
    cursor = mine.get(url).json()["cursor"]

    def changed() -> bool:
        nonlocal cursor
        page = mine.get(f"{url}?cursor={cursor}").json()
        cursor = page["cursor"]
        assert page["records"] == page["removed_records"] == []
        return bool(page["reminders_changed"])

    assert not changed()
    row = mine.post(care(garage), reminder(xsr)).json()
    assert changed()
    row = act(mine, garage, row, "snooze", {"until": "2027-01-20"}).json()
    assert changed()
    set_archived(xsr, actor=sari, archived=True)
    assert changed()
    set_archived(xsr, actor=sari, archived=False)
    assert changed()
    assert mine.delete(one(garage, row)).status_code == 204
    assert changed()
    assert not changed()
    # A record says nothing about reminders.
    assert mine.post(readings(garage), reading(xsr)).status_code == 201
    assert not mine.get(f"{url}?cursor={cursor}").json()["reminders_changed"]


def test_deleting_a_vehicle_takes_its_reminders(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    keep = mine.post(care(garage), reminder(add_vehicle(garage, "Avanza"))).json()
    done = mine.post(care(garage), reminder(xsr)).json()
    act(mine, garage, done, "complete")
    mine.post(care(garage), reminder(xsr))
    assert mine.delete(f"garages/{garage.pk}/vehicles/{xsr.pk}/").status_code == 204
    assert [str(row.pk) for row in Reminder.objects.all()] == [keep["id"]]


def test_the_database_refuses_half_a_distance_and_a_pointless_snooze(
    garage: Garage, sari: User, xsr: Vehicle
) -> None:
    for wrong in ({"due_value": "10"}, {"due_unit": "km"}, {"snoozed_until": "2027-01-01"}):
        with pytest.raises(IntegrityError), transaction.atomic():
            Reminder.objects.create(
                garage=garage, vehicle=xsr, author=sari, client_id=uuid4(), title="x", **wrong
            )


@pytest.mark.django_db(transaction=True)
def test_two_devices_finish_it_together(garage: Garage, sari: User, xsr: Vehicle) -> None:
    details = dict.fromkeys(("due_date", "due_odometer", "repeat", "last_done"))
    details |= {"title": "Oil", "notes": "", "warn_days": None, "warn_distance": None}
    details["payment"] = None
    row, _ = create_reminder(garage, actor=sari, client_id=uuid4(), vehicle_id=xsr.pk, **details)

    def finish() -> Reminder:
        try:
            return complete_reminder(garage, row.pk, 1, actor=sari)
        finally:
            connection.close()

    with ThreadPoolExecutor(4) as workers:
        done = [future.result(10) for future in [workers.submit(finish) for _ in range(4)]]
    assert len({one.completed_at for one in done}) == 1
    assert {one.version for one in done} == {2}
    assert not Record.objects.exists()
