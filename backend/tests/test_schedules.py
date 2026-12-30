"""Repeating work through the API: how it starts, moves, pauses and ends."""

from collections.abc import Callable
from datetime import date
from decimal import Decimal
from typing import Any
from uuid import uuid4

import pytest
from django.db import IntegrityError, transaction
from django.utils import timezone

from apps.accounts.models import User
from apps.care.due import DueStatus, due_of
from apps.care.models import Reminder, Schedule
from apps.care.recurrence import Period
from apps.garages.models import Garage, Role
from apps.garages.services import ensure_personal_garage
from apps.records.distance import vehicle_distance
from apps.vehicles.models import Vehicle
from apps.vehicles.services import set_archived

from .conftest import PASSWORD, Browser
from .test_care import act, care, one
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


YEARLY = {"every": 1, "period": "year"}
FAR = {"distance": {"entered_value": "5000", "entered_unit": "km"}}


def km(value: str) -> dict[str, str]:
    return {"entered_value": value, "entered_unit": "km"}


def schedule(vehicle: Vehicle, **changes: Any) -> dict[str, Any]:
    return {
        "client_id": str(uuid4()),
        "vehicle_id": str(vehicle.pk),
        "title": "Oil change",
        "repeat": YEARLY | FAR,
        "last_done": {"date": "2026-12-14", "at": "2026-12-14T05:00:00Z", "odometer": km("19500")},
        **changes,
    }


def details(row: dict[str, Any], **changes: Any) -> dict[str, Any]:
    """What the form sends back when only [changes] were made."""
    due, repeat = row["due_odometer"], row["repeat"]
    return {
        "title": row["title"],
        "notes": row["notes"],
        "due_date": row["due_date"],
        "due_odometer": due and {name: due[name] for name in ("entered_value", "entered_unit")},
        "repeat": repeat and {n: repeat[n] for n in ("every", "period", "distance", "fixed")},
        "warn_days": row["warn_days"],
        "warn_distance": row["warn_distance"],
        **changes,
    }


def test_the_last_time_gives_the_next(mine: Browser, garage: Garage, xsr: Vehicle) -> None:
    body = schedule(xsr)
    saved = mine.post(care(garage), body)
    row = saved.json()
    assert saved.status_code == 201
    assert row["due_date"] == "2027-12-14"
    assert row["due_odometer"] == {
        **km("24500.0"),
        "odometer_km": "24500.0",
        "set_at": "2026-12-14T05:00:00Z",  # The odometer of that day, even if replaced since.
    }
    assert row["repeat"] == {
        **YEARLY,
        "distance": km("5000.0"),
        "fixed": False,
        "anchor_date": "2026-12-14",
        "paused_at": None,
    }
    assert mine.get(care(garage)).json()["reminders"] == [row]
    # The answer may be lost. The same request again adds no second schedule.
    again = mine.post(care(garage), body)
    assert (again.status_code, again.json()) == (200, row)
    for change in (
        {"repeat": YEARLY},
        {"warn_days": 3},
        {"repeat": YEARLY | FAR | {"fixed": True}},
    ):
        refused = mine.post(care(garage), body | change)
        assert (refused.status_code, refused.json()["code"]) == (409, "conflict")
    assert Schedule.objects.count() == Reminder.objects.count() == 1


def test_without_a_reading_only_the_calendar_starts(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    # An older reading exists. It must not pass for the one nobody noted.
    assert mine.post(readings(garage), reading(xsr)).status_code == 201
    last = {"date": "2026-12-14", "at": "2026-12-14T05:00:00Z"}
    row = mine.post(care(garage), schedule(xsr, last_done=last)).json()
    assert (row["due_date"], row["due_odometer"]) == ("2027-12-14", None)
    far = mine.post(care(garage), schedule(xsr, last_done=last, repeat=FAR)).json()
    assert (far["due_date"], far["due_odometer"]) == (None, None)
    assert act(mine, garage, far, "snooze", {"until": "2027-01-20"}).status_code == 400
    # Renaming leaves it waiting, and the number can follow later.
    named = replace(mine, one(garage, far), details(far, title="Oil")).json()
    assert named["due_odometer"] is None
    given = replace(mine, one(garage, named), details(named, due_odometer=km("24500"))).json()
    assert given["due_odometer"]["odometer_km"] == "24500.0"


def test_a_known_next_target_needs_no_past(mine: Browser, garage: Garage, xsr: Vehicle) -> None:
    fixed = YEARLY | FAR | {"fixed": True}
    known = {"last_done": None, "due_date": "2027-01-31", "due_odometer": km("20000")}
    row = mine.post(care(garage), schedule(xsr, repeat=fixed, **known)).json()
    assert (row["due_date"], row["repeat"]["anchor_date"]) == ("2027-01-31", "2027-01-31")
    assert (row["due_odometer"]["odometer_km"], row["repeat"]["fixed"]) == ("20000.0", True)
    known["due_date"] = None
    either = mine.post(care(garage), schedule(xsr, repeat=fixed, **known)).json()
    assert (either["due_date"], either["repeat"]["anchor_date"]) == (None, None)


@pytest.mark.parametrize(
    "change",
    [
        {"repeat": {}},
        {"repeat": {"every": 1}},
        {"repeat": {"period": "month"}},
        {"repeat": {"every": 0, "period": "month"}},
        {"repeat": {"every": 1000, "period": "year"}},
        {"repeat": {"every": 1, "period": "decade"}},
        {"repeat": {"distance": km("0")}},
        {"repeat": None},  # Nothing repeats, so the last time says nothing.
        {"due_date": "2027-01-01"},  # Both the last time and the next.
        {"last_done": None},  # Neither.
        {"last_done": None, "repeat": FAR, "due_date": "2027-01-01"},
        {"last_done": None, "repeat": YEARLY, "due_odometer": km("20000")},
        {"last_done": {"date": "2999-01-01", "at": "2999-01-01T05:00:00Z"}},
        {"last_done": {"date": "2026-12-01", "at": "2026-12-14T05:00:00Z"}},
        {"last_done": {"date": "2026-12-14"}},
        {"warn_days": -1},
        {"warn_distance": km("-1")},
    ],
)
def test_impossible_schedules_are_refused(
    mine: Browser, garage: Garage, xsr: Vehicle, change: dict[str, Any]
) -> None:
    body = schedule(xsr)
    if change == {"last_done": None}:
        body["repeat"] = YEARLY
    answer = mine.post(care(garage), body | change)
    assert (answer.status_code, answer.json()["code"]) == (400, "invalid")
    assert not Schedule.objects.exists()
    assert not Reminder.objects.exists()


def test_editing_keeps_the_next_one_and_rescheduling_moves_it(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    last = {"date": "2026-08-31", "at": "2026-08-31T05:00:00Z"}
    monthly = {"every": 6, "period": "month", "fixed": True}
    row = mine.post(care(garage), schedule(xsr, last_done=last, repeat=monthly)).json()
    assert row["due_date"] == "2027-02-28"
    row = act(mine, garage, row, "snooze", {"until": "2027-02-10"}).json()

    # Another name and warning leave the date, the snooze and where the months count from.
    named = replace(mine, one(garage, row), details(row, title="Tax", warn_days=14)).json()
    kept = ("due_date", "snoozed_until", "repeat")
    assert [named[name] for name in kept] == [row[name] for name in kept]
    assert (named["title"], named["warn_days"]) == ("Tax", 14)
    slower = details(named)
    slower["repeat"] |= {"every": 12}
    slower = replace(mine, one(garage, named), slower).json()
    assert (slower["due_date"], slower["repeat"]["every"]) == ("2027-02-28", 12)

    moved = replace(mine, one(garage, slower), details(slower, due_date="2027-03-05")).json()
    assert (moved["snoozed_until"], moved["repeat"]["anchor_date"]) == (None, "2027-03-05")
    counted = details(moved, due_date=None, last_done=last)
    assert replace(mine, one(garage, moved), counted).json()["due_date"] == "2027-08-31"


def test_pausing_keeps_the_target(mine: Browser, garage: Garage, xsr: Vehicle) -> None:
    row = mine.post(care(garage), schedule(xsr)).json()
    paused = act(mine, garage, row, "pause", {"paused": True}).json()
    assert paused["repeat"].pop("paused_at") is not None
    assert paused["repeat"].items() <= row["repeat"].items()
    assert (paused["due_date"], paused["due_odometer"]) == (row["due_date"], row["due_odometer"])
    stale = act(mine, garage, row, "pause", {"paused": False})
    assert (stale.status_code, stale.json()["code"]) == (409, "stale_reminder")
    # Still in the list, and an edit does not start it again.
    [listed] = mine.get(care(garage)).json()["reminders"]
    renamed = replace(mine, one(garage, listed), details(listed, title="Oil")).json()
    assert renamed["repeat"]["paused_at"] == listed["repeat"]["paused_at"]
    twice = act(mine, garage, renamed, "pause", {"paused": True}).json()
    assert twice["repeat"]["paused_at"] == listed["repeat"]["paused_at"]
    running = act(mine, garage, twice, "pause", {"paused": False}).json()
    assert running["repeat"]["paused_at"] is None
    assert running["due_date"] == row["due_date"]

    once = mine.post(care(garage), schedule(xsr, repeat=None, last_done=None)).json()
    assert act(mine, garage, once, "pause", {"paused": True}).status_code == 400


def test_a_schedule_does_not_end_by_accident(mine: Browser, garage: Garage, xsr: Vehicle) -> None:
    row = mine.post(care(garage), schedule(xsr)).json()
    assert act(mine, garage, row, "complete").status_code == 400
    assert mine.get(care(garage)).json()["reminders"] == [row]
    # Without repeat it happens once more, on the same date.
    once = replace(mine, one(garage, row), details(row, repeat=None)).json()
    assert (once["repeat"], once["due_date"]) == (None, row["due_date"])
    assert not Schedule.objects.exists()
    assert act(mine, garage, once, "complete").status_code == 200
    # A one-off can start repeating as well.
    plain = mine.post(care(garage), schedule(xsr, repeat=None, last_done=None)).json()
    again = replace(mine, one(garage, plain), details(plain, repeat=YEARLY, due_date="2027-05-01"))
    assert again.json()["repeat"]["period"] == "year"
    assert mine.delete(one(garage, again.json())).status_code == 204
    assert not Schedule.objects.exists()


def test_archiving_and_deleting_a_vehicle(
    mine: Browser, garage: Garage, sari: User, xsr: Vehicle
) -> None:
    row = mine.post(care(garage), schedule(xsr)).json()
    kept = mine.post(care(garage), schedule(add_vehicle(garage, "Avanza"))).json()
    set_archived(xsr, actor=sari, archived=True)
    assert mine.get(care(garage)).json()["reminders"] == [kept]
    refused = act(mine, garage, row, "pause", {"paused": True})
    assert (refused.status_code, refused.json()["code"]) == (409, "vehicle_archived")
    set_archived(xsr, actor=sari, archived=False)
    assert mine.get(care(garage)).json()["reminders"] == [row, kept]
    assert mine.delete(f"garages/{garage.pk}/vehicles/{xsr.pk}/").status_code == 204
    assert [str(left.occurrences.get().pk) for left in Schedule.objects.all()] == [kept["id"]]


def test_only_writers_of_this_garage_pause(
    mine: Browser, garage: Garage, sari: User, xsr: Vehicle, new_browser: Callable[[], Browser]
) -> None:
    row = mine.post(care(garage), schedule(xsr)).json()
    budi = User.objects.create_superuser("budi", PASSWORD)
    theirs = ensure_personal_garage(budi)
    other = new_browser()
    other.login("budi")
    for target in (garage, theirs):
        assert act(other, target, row, "pause", {"paused": True}).status_code == 404
        assert other.post(care(target), schedule(xsr)).status_code == 404
        assert replace(other, one(target, row), details(row, repeat=None)).status_code == 404
    garage.memberships.filter(user=sari).update(role=Role.VIEWER)
    assert act(mine, garage, row, "pause", {"paused": True}).status_code == 403
    assert mine.post(care(garage), schedule(xsr)).status_code == 403
    assert mine.get(care(garage)).json()["reminders"] == [row]


def test_other_devices_hear_of_a_pause(mine: Browser, garage: Garage, xsr: Vehicle) -> None:
    url = f"garages/{garage.pk}/changes/"
    row = mine.post(care(garage), schedule(xsr)).json()
    cursor = mine.get(url).json()["cursor"]
    assert not mine.get(f"{url}?cursor={cursor}").json()["reminders_changed"]
    act(mine, garage, row, "pause", {"paused": True})
    assert mine.get(f"{url}?cursor={cursor}").json()["reminders_changed"]


def test_the_server_can_tell_how_a_saved_schedule_stands(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    body = reading(xsr, entered_value="24100", occurred_at="2026-12-14T06:00:00Z")
    assert mine.post(readings(garage), body).status_code == 201
    mine.post(care(garage), schedule(xsr))
    saved = Reminder.objects.get()

    def stands(on: date) -> Any:
        return due_of(saved, today=on, distance=vehicle_distance(xsr))

    due = stands(date(2026, 12, 29))
    assert (due.status, due.km, due.stale) == (DueStatus.DUE_SOON, Decimal("400.0"), False)
    assert stands(date(2027, 12, 14)).status == DueStatus.DUE
    assert stands(date(2027, 12, 14)).stale
    saved.warn_value, saved.warn_unit = Decimal(100), "km"
    assert stands(date(2026, 12, 29)).status == DueStatus.ON_TRACK


def test_the_database_keeps_schedules_whole(garage: Garage, sari: User, xsr: Vehicle) -> None:
    for wrong in (
        {},
        {"every": 1},
        {"period": Period.MONTH},
        {"every": 0, "period": Period.MONTH},
        {"distance_value": 10},
        {"distance_value": 0, "distance_unit": "km"},
        {"every": 1, "period": Period.MONTH, "distance_unit": "km"},
    ):
        with pytest.raises(IntegrityError), transaction.atomic():
            Schedule.objects.create(vehicle=xsr, **wrong)
    good = Schedule.objects.create(vehicle=xsr, every=1, period=Period.MONTH)

    def occurrence(**values: Any) -> Reminder:
        return Reminder.objects.create(
            garage=garage, vehicle=xsr, author=sari, client_id=uuid4(), title="x", **values
        )

    # Past occurrences stay with their schedule, and only one is open.
    occurrence(schedule=good, completed_at=timezone.now())
    occurrence(schedule=good, completed_at=timezone.now())
    occurrence(schedule=good)
    halves: list[dict[str, Any]] = [{"schedule": good}, {"warn_value": 10}, {"warn_unit": "km"}]
    for wrong in halves:
        with pytest.raises(IntegrityError), transaction.atomic():
            occurrence(**wrong)
    assert good.occurrences.count() == 3
