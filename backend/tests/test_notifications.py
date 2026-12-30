"""What people are told, exactly once, and what must never go out. ntfy is always a fake here."""

import json
import os
import signal
import subprocess
import sys
import threading
import time
from collections.abc import Callable, Iterator
from datetime import UTC, date, datetime, timedelta
from pathlib import Path
from types import SimpleNamespace
from typing import Any
from uuid import uuid4

import pytest
from django.core.management import call_command
from django.db import connection
from django.utils import timezone

from apps.accounts.models import User
from apps.garages.models import Garage, GarageMembership, Role
from apps.garages.services import ensure_personal_garage
from apps.notifications import delivery, services
from apps.notifications.models import (
    NotificationPreferences,
    ReminderAlert,
    VehicleSubscription,
)
from apps.notifications.prompts import asked_on, wants_reading
from apps.operations import jobs
from apps.operations.models import BackgroundJob, InstallationSettings, JobStatus
from apps.vehicles.models import Vehicle
from apps.vehicles.services import set_archived

from .conftest import PASSWORD, Browser
from .fake_ntfy import FakeNtfy
from .test_care import act, care, one, reminder
from .test_completion import log, visit
from .test_corrections import replace
from .test_records import add_vehicle, reading, readings, timeline
from .test_schedules import km, schedule

pytestmark = pytest.mark.django_db
Row = dict[str, Any]
BACKEND = Path(__file__).resolve().parent.parent
PREFERENCES = "notifications/preferences/"
PROMPTS = json.loads((BACKEND.parent / "fixtures/calculations/odometer_prompt.json").read_text())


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


@pytest.fixture
def ntfy(db: None) -> Iterator[FakeNtfy]:
    with FakeNtfy() as fake:
        InstallationSettings.objects.update_or_create(
            pk=InstallationSettings.ONLY,
            defaults={"ntfy_enabled": True, "ntfy_server": fake.address},
        )
        yield fake


class Clock:
    """The time as notifications see it. Sessions and records keep the real one."""

    def __init__(self, monkeypatch: pytest.MonkeyPatch) -> None:
        self.now = datetime(2026, 12, 29, 5, 0, tzinfo=UTC)
        stopped = SimpleNamespace(now=lambda: self.now)
        monkeypatch.setattr(delivery, "timezone", stopped)
        monkeypatch.setattr(services, "timezone", stopped)

    def go(self, day: str, hour: int = 5) -> None:
        self.now = datetime.fromisoformat(f"{day}T{hour:02}:00:00+00:00")


@pytest.fixture
def clock(monkeypatch: pytest.MonkeyPatch) -> Clock:
    return Clock(monkeypatch)


def prefer(browser: Browser, **changes: Any) -> Any:
    return browser.patch(PREFERENCES, changes)


def listen(browser: Browser, **changes: Any) -> Row:
    chosen = {"ntfy_enabled": True, "language": "en", "time_zone": "Asia/Jakarta", **changes}
    answer = prefer(browser, **chosen)
    assert answer.status_code == 200, answer.content
    saved: Row = answer.json()
    return saved


def by_date(vehicle: Vehicle, day: str, **changes: Any) -> Row:
    return reminder(vehicle, **{"due_date": day, "due_odometer": None, **changes})


def add(browser: Browser, garage: Garage, body: Row) -> Row:
    answer = browser.post(care(garage), body)
    assert answer.status_code == 201, answer.content
    saved: Row = answer.json()
    return saved


def current(browser: Browser, garage: Garage, row: Row) -> Row:
    rows: list[Row] = browser.get(care(garage)).json()["reminders"]
    return next(other for other in rows if other["id"] == row["id"])


# Preferences


def test_nothing_is_sent_until_somebody_asks(mine: Browser, ntfy: FakeNtfy) -> None:
    assert mine.get(PREFERENCES).json() == {
        "count_in_app": True,
        "all_vehicles": True,
        "vehicle_ids": [],
        "odometer_days": None,
        "odometer_from": None,
        "ntfy_available": True,
        "ntfy_server": ntfy.address,
        "ntfy_enabled": False,
        "ntfy_topic": "",
        "ntfy_failing": False,
        "language": "en",
        "time_zone": "UTC",
    }
    assert not NotificationPreferences.objects.exists()


def test_each_change_keeps_the_others(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy
) -> None:
    first = listen(mine)
    assert first["ntfy_topic"].startswith("odometrix_")
    assert len(first["ntfy_topic"]) == 26
    assert prefer(mine, count_in_app=False).status_code == 200
    changed = prefer(mine, all_vehicles=False, vehicle_ids=[str(xsr.pk)]).json()
    assert changed == first | {
        "count_in_app": False,
        "all_vehicles": False,
        "vehicle_ids": [str(xsr.pk)],
    }
    # Off hides the topic, and on brings the same one back, so a phone stays subscribed.
    assert prefer(mine, ntfy_enabled=False).json()["ntfy_topic"] == ""
    assert prefer(mine, ntfy_enabled=True).json()["ntfy_topic"] == first["ntfy_topic"]
    renewed = mine.post("notifications/topic/")
    assert renewed.status_code == 200
    assert renewed.json()["ntfy_topic"] not in ("", first["ntfy_topic"])


@pytest.mark.parametrize(
    "wrong",
    [
        {"odometer_days": 0},
        {"odometer_days": 366},
        {"language": "fr"},
        {"vehicle_ids": ["nothing"]},
        {"vehicle_ids": [str(uuid4())]},
        {"time_zone": "x" * 65},
    ],
)
def test_impossible_preferences_change_nothing(mine: Browser, wrong: Row) -> None:
    answer = prefer(mine, count_in_app=False, **wrong)
    assert (answer.status_code, answer.json()["code"]) == (400, "invalid")
    assert mine.get(PREFERENCES).json()["count_in_app"] is True


@pytest.mark.parametrize("zone", ["Mars/Olympus", "../../etc/passwd", "/etc/localtime"])
def test_an_unknown_time_zone_counts_as_utc(mine: Browser, zone: str) -> None:
    assert prefer(mine, time_zone=zone).json()["time_zone"] == "UTC"


def test_ntfy_needs_the_installation(mine: Browser, garage: Garage, xsr: Vehicle) -> None:
    refused = prefer(mine, ntfy_enabled=True)
    assert (refused.status_code, refused.json()["code"]) == (409, "ntfy_unavailable")
    assert mine.post("notifications/topic/").status_code == 400
    # Everything else works without it.
    assert prefer(mine, odometer_days=30, count_in_app=False).status_code == 200


def test_preferences_and_vehicles_stay_private(
    mine: Browser,
    garage: Garage,
    xsr: Vehicle,
    ntfy: FakeNtfy,
    owner: User,
    new_browser: Callable[[], Browser],
) -> None:
    topic = listen(mine, all_vehicles=False, vehicle_ids=[str(xsr.pk)])["ntfy_topic"]
    stranger = new_browser()
    assert stranger.get(PREFERENCES).status_code == 401
    stranger.session()
    assert stranger.patch(PREFERENCES, {"count_in_app": False}).status_code in (401, 403)
    # An administrator without membership is a stranger too.
    assert stranger.login("owner").status_code == 200
    assert topic not in stranger.get(PREFERENCES).content.decode()
    refused = prefer(stranger, vehicle_ids=[str(xsr.pk)])
    unknown = prefer(stranger, vehicle_ids=[str(uuid4())])
    assert (refused.status_code, refused.json()) == (400, unknown.json())
    page = stranger.http.get("/admin/").content.decode()
    assert topic not in page and "XSR 155" not in page


# Transitions


def test_each_transition_is_told_once(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    topic = listen(mine)["ntfy_topic"]
    row = add(mine, garage, by_date(xsr, "2027-01-10", title="Oli & filter “asli”"))
    for day in ("2026-12-29", "2027-01-02", "2027-01-03", "2027-01-04", "2027-01-09"):
        clock.go(day)
        delivery.run()
        delivery.run()
    assert ntfy.messages == [
        {
            "topic": topic,
            "title": "Oli & filter “asli” · XSR 155",
            "message": "Due soon · Jan 10, 2027",
            "click": f"http://localhost:8080/care/reminder?reminder={row['id']}",
        }
    ]
    assert ntfy.authorization == ["Bearer tk_tests-only-notification-credential"]
    for day in ("2027-01-10", "2027-01-11", "2027-02-11"):
        clock.go(day)
        delivery.run()
        delivery.run()
    assert [status for _, status in ntfy.said] == ["Due soon", "Due", "Overdue"]


def test_the_day_is_the_owners(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    listen(mine, language="id")
    due = by_date(xsr, "2026-12-30", due_odometer=km("18800"), warn_days=0)
    add(mine, garage, due)
    clock.go("2026-12-29", 16)
    delivery.run()
    assert ntfy.messages == []
    clock.go("2026-12-29", 17)  # Midnight in Jakarta.
    delivery.run()
    assert ntfy.messages[0]["message"] == "Jatuh tempo · 18.800 km atau 30 Des 2026"


def test_missing_readings_raise_no_alarm_until_one_arrives(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    listen(mine)
    far = reminder(xsr, due_date=None, due_odometer=km("18800"))
    waits = schedule(
        xsr,
        title="Chain",
        repeat={"distance": km("5000")},
        last_done={"date": "2026-12-01", "at": "2026-12-01T05:00:00Z"},
    )
    add(mine, garage, far)
    add(mine, garage, waits)
    delivery.run()
    assert ntfy.messages == []
    for value, day in (("18750", "2026-12-26"), ("18800", "2026-12-27"), ("18800.1", "2026-12-28")):
        saved = mine.post(
            readings(garage),
            reading(xsr, occurred_at=f"{day}T05:00:00Z", **km(value)),
        )
        assert saved.status_code == 201, saved.content
        delivery.run()
    assert ntfy.said == [
        ("Oil change · XSR 155", "Due soon"),
        ("Oil change · XSR 155", "Due"),
        ("Oil change · XSR 155", "Overdue"),
    ]


def test_a_corrected_reading_takes_the_alarm_back_for_the_real_one(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    listen(mine)
    add(mine, garage, reminder(xsr, due_date=None, due_odometer=km("18800")))
    typo = reading(xsr, occurred_at="2026-12-20T05:00:00Z", **km("81000"))
    saved = mine.post(readings(garage), typo).json()
    delivery.run()
    assert [status for _, status in ntfy.said] == ["Overdue"]
    url = f"{timeline(garage)}{saved['id']}/?version={saved['version']}"
    right = replace(mine, url, {"reading": typo | km("18000")})
    assert right.status_code == 200, right.content
    delivery.run()
    late = reading(xsr, occurred_at="2026-12-28T05:00:00Z", **km("18900"))
    assert mine.post(readings(garage), late).status_code == 201
    delivery.run()
    delivery.run()
    assert [status for _, status in ntfy.said] == ["Overdue", "Overdue"]


# What stays quiet


def test_snoozing_holds_messages_back_and_tells_only_what_is_new(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    listen(mine)
    row = add(mine, garage, by_date(xsr, "2026-12-31"))
    delivery.run()
    assert act(mine, garage, row, "snooze", {"until": "2027-01-05"}).status_code == 200
    for day in ("2026-12-31", "2027-01-01", "2027-01-04"):
        clock.go(day)
        delivery.run()
    assert [status for _, status in ntfy.said] == ["Due soon"]
    clock.go("2027-01-05")
    delivery.run()
    delivery.run()
    assert [status for _, status in ntfy.said] == ["Due soon", "Overdue"]


def test_a_new_target_starts_again(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    listen(mine)
    row = add(mine, garage, by_date(xsr, "2026-12-29"))
    delivery.run()
    moved = {"title": "Oil change", "due_date": "2027-01-20"}
    assert replace(mine, one(garage, row), moved).status_code == 200
    for day in ("2026-12-30", "2027-01-20"):
        clock.go(day)
        delivery.run()
    renamed = {"title": "Oil and filter", "due_date": "2027-01-20"}
    row = current(mine, garage, row)
    assert replace(mine, one(garage, row), renamed).status_code == 200
    delivery.run()
    assert [status for _, status in ntfy.said] == ["Due", "Due"]


def test_pausing_archiving_and_deleting_send_nothing(
    mine: Browser, garage: Garage, xsr: Vehicle, sari: User, ntfy: FakeNtfy, clock: Clock
) -> None:
    listen(mine)
    known: Row = {"last_done": None, "repeat": {"every": 1, "period": "year"}}
    paused = add(mine, garage, schedule(xsr, **known, due_date="2026-12-29"))
    assert act(mine, garage, paused, "pause", {"paused": True}).status_code == 200
    gone = add(mine, garage, by_date(xsr, "2026-12-29", title="Gone"))
    assert mine.delete(one(garage, gone)).status_code == 204
    done = add(mine, garage, by_date(xsr, "2026-12-29", title="Done"))
    assert act(mine, garage, done, "complete").status_code == 200
    delivery.run()
    assert ntfy.messages == []

    row = current(mine, garage, paused)
    assert act(mine, garage, row, "pause", {"paused": False}).status_code == 200
    set_archived(xsr, actor=sari, archived=True)
    delivery.run()
    assert ntfy.messages == []
    set_archived(xsr, actor=sari, archived=False)
    delivery.run()
    delivery.run()
    assert [status for _, status in ntfy.said] == ["Due"]


def test_only_chosen_vehicles_and_only_while_messages_are_on(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    avanza = add_vehicle(garage, "Avanza")
    listen(mine, all_vehicles=False, vehicle_ids=[str(avanza.pk)])
    add(mine, garage, by_date(xsr, "2026-12-29"))
    add(mine, garage, by_date(avanza, "2026-12-29"))
    delivery.run()
    assert [title for title, _ in ntfy.said] == ["Oil change · Avanza"]
    prefer(mine, all_vehicles=True, ntfy_enabled=False)
    delivery.run()
    assert len(ntfy.messages) == 1
    prefer(mine, ntfy_enabled=True)
    delivery.run()
    delivery.run()
    assert [title for title, _ in ntfy.said] == ["Oil change · Avanza", "Oil change · XSR 155"]


def test_messages_follow_membership_and_active_accounts(
    mine: Browser,
    garage: Garage,
    xsr: Vehicle,
    sari: User,
    ntfy: FakeNtfy,
    clock: Clock,
    new_browser: Callable[[], Browser],
) -> None:
    budi = User.objects.create_user("budi", PASSWORD)
    ensure_personal_garage(budi)
    his = new_browser()
    his.login("budi")
    topics = {name: listen(who)["ntfy_topic"] for name, who in (("sari", mine), ("budi", his))}
    add(mine, garage, by_date(xsr, "2026-12-31"))
    delivery.run()
    assert [row["topic"] for row in ntfy.messages] == [topics["sari"]]

    member = GarageMembership.objects.create(garage=garage, user=budi, role=Role.VIEWER)
    delivery.run()
    assert [row["topic"] for row in ntfy.messages] == [topics["sari"], topics["budi"]]
    clock.go("2026-12-31")
    member.delete()
    User.objects.filter(pk=sari.pk).update(is_active=False)
    delivery.run()
    assert len(ntfy.messages) == 2


def test_the_administrator_can_stop_everything(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    listen(mine)
    add(mine, garage, by_date(xsr, "2026-12-29"))
    InstallationSettings.objects.update(ntfy_enabled=False)
    delivery.run()
    assert ntfy.messages == []
    shown = mine.get(PREFERENCES).json()
    assert (shown["ntfy_available"], shown["ntfy_server"], shown["ntfy_enabled"]) == (
        False,
        "",
        True,
    )


# Completion


def test_completing_correcting_and_undoing_never_repeat_a_message(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    listen(mine)
    yearly = {"every": 1, "period": "year"}
    row = add(mine, garage, schedule(xsr, last_done=None, repeat=yearly, due_date="2026-12-29"))
    delivery.run()
    assert [status for _, status in ntfy.said] == ["Due"]

    body = visit(xsr, row)
    saved = log(mine, garage, body).json()
    clock.go("2026-12-30")
    delivery.run()
    assert len(ntfy.messages) == 1  # The next one is a year ahead.

    # Undo opens the first one again. Its owner knows it was due, not that it is late now.
    clock.go("2026-12-29", 6)
    assert mine.delete(f"{timeline(garage)}{saved['id']}/?version=1").status_code == 204
    assert current(mine, garage, row)["completed_at"] is None
    delivery.run()
    assert len(ntfy.messages) == 1
    clock.go("2026-12-30")
    delivery.run()
    delivery.run()
    assert [status for _, status in ntfy.said] == ["Due", "Overdue"]

    # Logged, undone and logged once more, the next occurrence keeps its ID and is told once.
    again = log(mine, garage, visit(xsr, row)).json()
    clock.go("2027-12-29")
    delivery.run()
    assert mine.delete(f"{timeline(garage)}{again['id']}/?version=1").status_code == 204
    log(mine, garage, visit(xsr, row))
    delivery.run()
    assert [status for _, status in ntfy.said] == ["Due", "Overdue", "Due"]

    # A correction moves the target, and the new one counts for itself.
    last = mine.get(timeline(garage)).json()["records"][0]
    moved = visit(xsr, row, on="2026-12-28")
    url = f"{timeline(garage)}{last['id']}/?version={last['version']}"
    corrected = replace(mine, url, {"maintenance": moved | {"client_id": last["client_id"]}})
    assert corrected.status_code == 200, corrected.content
    delivery.run()
    delivery.run()
    assert [status for _, status in ntfy.said] == ["Due", "Overdue", "Due", "Overdue"]


# Delivery


def test_a_refusal_is_tried_again_later_and_harms_nothing(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock, caplog: Any
) -> None:
    topic = listen(mine)["ntfy_topic"]
    row = add(mine, garage, by_date(xsr, "2026-12-29"))
    ntfy.status = 500
    delivery.run()
    delivery.run()
    assert len(ntfy.messages) == 1  # Not again before its time.
    assert mine.get(PREFERENCES).json()["ntfy_failing"] is True
    assert "HTTP 500" in caplog.text
    for private in (topic, "Oil change", "XSR 155", "tk_tests-only"):
        assert private not in caplog.text
    # Everything about the vehicle works meanwhile.
    assert mine.post(readings(garage), reading(xsr)).status_code == 201
    assert current(mine, garage, row) == row

    clock.now += timedelta(minutes=5)
    delivery.run()
    clock.now += timedelta(minutes=5)
    delivery.run()
    assert len(ntfy.messages) == 2  # The pause grows.
    clock.now += timedelta(minutes=5)
    ntfy.status = 200
    delivery.run()
    clock.now += timedelta(hours=1)
    delivery.run()
    assert len(ntfy.messages) == 3
    assert mine.get(PREFERENCES).json()["ntfy_failing"] is False


@pytest.mark.parametrize("action", ["complete", "snooze", "delete", "archive", "off", "unfollow"])
def test_what_is_settled_before_a_retry_is_never_sent(
    mine: Browser,
    garage: Garage,
    xsr: Vehicle,
    sari: User,
    ntfy: FakeNtfy,
    clock: Clock,
    action: str,
) -> None:
    listen(mine)
    row = add(mine, garage, by_date(xsr, "2026-12-29"))
    ntfy.close()
    delivery.run()
    ntfy.open()
    settled: dict[str, Callable[[], object]] = {
        "complete": lambda: log(mine, garage, visit(xsr, row)),
        "snooze": lambda: act(mine, garage, row, "snooze", {"until": "2027-02-01"}),
        "delete": lambda: mine.delete(one(garage, row)),
        "archive": lambda: set_archived(xsr, actor=sari, archived=True),
        "off": lambda: prefer(mine, ntfy_enabled=False),
        "unfollow": lambda: prefer(mine, all_vehicles=False),
    }
    settled[action]()
    clock.now += timedelta(hours=7)
    delivery.run()
    assert ntfy.messages == []


def test_an_unreachable_server_ends_the_round_and_nothing_is_lost(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    listen(mine)
    for title in ("One", "Two"):
        add(mine, garage, by_date(xsr, "2026-12-29", title=title))
    ntfy.close()
    delivery.run()
    ntfy.open()
    clock.go("2026-12-30")
    delivery.run()
    delivery.run()
    # Only where they stand now, not each step on the way.
    assert ntfy.said == [("One · XSR 155", "Overdue"), ("Two · XSR 155", "Overdue")]


@pytest.mark.parametrize("fault", ["hang_up", "bad_gateway", "timeout"])
def test_a_message_that_may_have_arrived_is_not_repeated(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock, fault: str
) -> None:
    listen(mine)
    add(mine, garage, by_date(xsr, "2026-12-29"))
    if fault == "hang_up":
        ntfy.hang_up = True
    else:
        ntfy.status = 502 if fault == "bad_gateway" else 504
    delivery.run()
    assert mine.get(PREFERENCES).json()["ntfy_failing"] is True
    ntfy.hang_up, ntfy.status = False, 200
    clock.now += timedelta(hours=7)
    delivery.run()
    clock.go("2026-12-30")
    delivery.run()
    assert [status for _, status in ntfy.said] == ["Due", "Overdue"]


def test_the_token_never_follows_a_redirect(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    listen(mine)
    add(mine, garage, by_date(xsr, "2026-12-29"))
    ntfy.status = 302
    delivery.run()
    assert len(ntfy.messages) == 1
    assert ReminderAlert.objects.get().told == ""


def test_a_round_that_takes_too_long_goes_on_in_the_next(
    mine: Browser,
    garage: Garage,
    xsr: Vehicle,
    ntfy: FakeNtfy,
    clock: Clock,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    listen(mine)
    for title in ("One", "Two", "Three"):
        add(mine, garage, by_date(xsr, "2026-12-29", title=title))
    elapsed = iter(range(0, 1000, 15))
    monkeypatch.setattr(delivery, "time", SimpleNamespace(monotonic=lambda: next(elapsed)))
    delivery.run()
    assert len(ntfy.messages) == 1
    monkeypatch.setattr(delivery, "time", SimpleNamespace(monotonic=lambda: 0))
    delivery.run()
    assert [title.split()[0] for title, _ in ntfy.said] == ["One", "Two", "Three"]


# The odometer prompt


@pytest.mark.parametrize("case", PROMPTS["cases"], ids=lambda case: case["name"])
def test_when_to_ask_for_a_reading(case: Row) -> None:
    chosen, today, last = (date.fromisoformat(case[key]) for key in ("chosen", "today", "last"))
    asked = asked_on(chosen, case["every"], today)
    assert (asked and asked.isoformat()) == case["asked"]
    assert (asked is not None and wants_reading(last, asked, case["every"])) == case["wants"]


def test_the_odometer_prompt_comes_once_per_interval_until_it_is_off(
    mine: Browser, garage: Garage, ntfy: FakeNtfy, clock: Clock
) -> None:
    for nth, name in enumerate(("Avanza", "XSR 155"), start=1):
        added = add_vehicle(garage, name)
        Vehicle.objects.filter(pk=added.pk).update(created_at=datetime(2026, 1, nth, tzinfo=UTC))
    listen(mine)
    clock.go("2026-12-31")
    delivery.run()
    assert ntfy.messages == []  # Off unless somebody chooses it.

    clock.go("2026-12-01")
    assert prefer(mine, odometer_days=7).json()["odometer_from"] == "2026-12-01"
    for day in ("2026-12-07", "2026-12-08", "2026-12-09", "2026-12-14"):
        clock.go(day)
        delivery.run()
        delivery.run()
    [message] = ntfy.messages
    assert (message["title"], message["message"]) == ("Note the odometer", "Avanza, XSR 155")
    assert message["click"] == "http://localhost:8080/care"

    avanza = Vehicle.objects.get(name="Avanza")
    noted = reading(avanza, occurred_at="2026-12-14T05:00:00Z")
    assert mine.post(readings(garage), noted).status_code == 201
    prefer(mine, odometer_days=7)  # The same number again does not start over.
    clock.go("2026-12-15")
    delivery.run()
    assert ntfy.messages[1]["message"] == "XSR 155"

    assert prefer(mine, odometer_days=None).json()["odometer_from"] is None
    for day in ("2026-12-22", "2026-12-29", "2027-06-01"):
        clock.go(day)
        delivery.run()
    assert len(ntfy.messages) == 2


def test_a_failed_prompt_is_cancelled_by_turning_it_off(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    Vehicle.objects.update(created_at=datetime(2026, 1, 1, tzinfo=UTC))
    listen(mine, odometer_days=7)
    ntfy.close()
    clock.go("2027-01-05")
    delivery.run()
    ntfy.open()
    prefer(mine, odometer_days=None)
    clock.go("2027-01-06")
    delivery.run()
    assert ntfy.messages == []
    prefer(mine, odometer_days=7)
    ntfy.status = 503
    clock.go("2027-01-13")
    delivery.run()
    ntfy.status = 200
    clock.go("2027-01-14")
    delivery.run()
    delivery.run()
    assert len(ntfy.messages) == 2  # The refused one, and the one that went through.


# The worker


def test_the_worker_does_this_by_itself_and_forgets_old_runs(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy
) -> None:
    listen(mine)
    add(mine, garage, by_date(xsr, timezone.now().date().isoformat()))
    old = timezone.now() - timedelta(days=15)
    BackgroundJob.objects.create(
        name="notify", status=JobStatus.SUCCEEDED, scheduled_for=old, finished_at=old
    )
    for _ in range(2):
        call_command("run_worker", "--once")
        BackgroundJob.objects.filter(name="notify").update(scheduled_for=timezone.now())
    assert len(ntfy.messages) == 1
    assert not BackgroundJob.objects.filter(finished_at=old).exists()
    upcoming = BackgroundJob.objects.get(name="notify", status=JobStatus.PENDING)
    assert upcoming.recurring


@pytest.mark.django_db(transaction=True)
def test_two_rounds_at_once_send_one_message(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy
) -> None:
    listen(mine)
    add(mine, garage, by_date(xsr, "2026-01-01"))
    ntfy.arrived = lambda: time.sleep(0.2)

    def work() -> None:
        try:
            delivery.run()
        finally:
            connection.close()

    threads = [threading.Thread(target=work) for _ in range(4)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    assert len(ntfy.messages) == 1


@pytest.mark.django_db(transaction=True)
def test_a_worker_killed_while_sending_does_not_repeat_itself(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy
) -> None:
    listen(mine)
    add(mine, garage, by_date(xsr, "2026-01-01"))
    arrived, release = threading.Event(), threading.Event()

    def hold() -> None:
        arrived.set()
        release.wait(20)

    ntfy.arrived = hold
    environment = os.environ | {
        "DJANGO_SETTINGS_MODULE": "tests.settings",
        "ODX_DB_NAME": str(connection.settings_dict["NAME"]),
    }
    worker = subprocess.Popen(
        [sys.executable, "manage.py", "run_worker", "--poll-seconds", "0.1"],
        cwd=BACKEND,
        env=environment,
    )
    try:
        assert arrived.wait(30)
    finally:
        worker.send_signal(signal.SIGKILL)
        worker.wait()
        release.set()
    ntfy.arrived = lambda: None

    deadline = time.monotonic() + 10
    while not jobs.recover_abandoned():  # Its lock goes with its connection.
        assert time.monotonic() < deadline
        time.sleep(0.05)
    BackgroundJob.objects.filter(name="notify").update(scheduled_for=timezone.now())
    call_command("run_worker", "--once")
    assert BackgroundJob.objects.filter(name="notify", status=JobStatus.SUCCEEDED).exists()
    assert len(ntfy.messages) == 1


def test_deleting_a_vehicle_takes_its_alerts_along(
    mine: Browser, garage: Garage, xsr: Vehicle, ntfy: FakeNtfy, clock: Clock
) -> None:
    listen(mine, vehicle_ids=[str(xsr.pk)])
    add(mine, garage, by_date(xsr, "2026-12-29"))
    delivery.run()
    assert mine.delete(f"garages/{garage.pk}/vehicles/{xsr.pk}/").status_code == 204
    assert not ReminderAlert.objects.exists()
    assert not VehicleSubscription.objects.exists()
    assert services.described(User.objects.get(username="sari"))["vehicle_ids"] == []
