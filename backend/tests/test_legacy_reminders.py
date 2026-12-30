"""Legacy reminders and plans arrive in Care as open work. Nothing is completed or paid by that."""

from collections.abc import Callable
from datetime import UTC, date, datetime
from decimal import Decimal
from typing import Any
from uuid import uuid4

import pytest
from django.db.models import Sum

from apps.accounts.models import User
from apps.care.due import DueStatus, due_of
from apps.care.models import Completion, Reminder, Schedule
from apps.care.services import complete_reminder, delete_reminder, replace_reminder
from apps.garages.models import Garage
from apps.garages.services import ensure_personal_garage
from apps.legacy import importing
from apps.legacy.models import ImportedReminder
from apps.legacy.reminders import Work, convert_work
from apps.legacy.rules import Destination
from apps.legacy.sources import Source
from apps.records.distance import vehicle_distance
from apps.records.models import MeterChange, ReadingDetail, Record
from apps.vehicles.models import Vehicle
from apps.vehicles.services import set_archived

from .conftest import Browser
from .legacy_sources import (
    KINDS,
    MAPPED,
    MAPPED_SPARSE,
    Bring,
    Import,
    facts,
    legacy,
    litedb,
    sign_in,
)

AS_OF = date(2026, 6, 30)  # The day of the synthetic sources.
MILEAGES = ("gasrecords", "servicerecords", "collisionrecords", "upgraderecords", "odometerrecords")


def reminder(number: int, title: str) -> Reminder:
    return legacy(number).reminders.select_related("schedule").get(title=title, completed_at=None)


def care() -> list[Any]:
    """What Care holds, without the ids and moments that differ from one import to the next."""
    names = (
        "vehicle__name", "title", "notes", "due_date", "due_value", "due_unit", "due_km",
        "warn_days", "warn_value", "warn_unit", "payment_category", "payment_amount",
        "snoozed_until", "completed_at", "author__username", "schedule__every", "schedule__period",
        "schedule__distance_value", "schedule__distance_unit", "schedule__fixed",
        "schedule__anchor_date", "schedule__paused_at",
    )  # fmt: skip
    return sorted(Reminder.objects.values(*names), key=str)


def problems(caught: "pytest.ExceptionInfo[importing.Unresolved]") -> list[str]:
    return [problem.code for problem in caught.value.preview.problems]


def found(result: importing.Import, table: str = "reminderrecords") -> dict[str, list[int]]:
    return {f.code: f.records for f in result.preview.findings if f.table == table}


def change(source: Source, number: int, **changes: Any) -> Source:
    (record,) = [r for r in source.documents["reminderrecords"] if r["Id"] == number]
    record |= changes
    return source


# Reconciliation with what the source holds


@pytest.mark.parametrize("kind", KINDS)
def test_dates_distances_and_intervals_arrive(
    import_: Import, people: tuple[User, User], kind: str
) -> None:
    report = import_(kind, *MAPPED)
    known = facts("primary")
    assert Reminder.objects.count() == 8
    oil = reminder(1, "Oil change")
    assert (oil.due_date, oil.due_value, oil.due_unit) == (date(2026, 9, 11), Decimal(78031), "km")
    assert oil.schedule is not None
    assert (oil.schedule.every, oil.schedule.period) == (6, "month")
    assert (oil.schedule.distance_value, oil.schedule.distance_unit) == (Decimal(5000), "km")
    assert not oil.schedule.fixed
    insurance = legacy(1).reminders.get(title="Renew insurance", due_date__isnull=False)
    assert insurance.schedule is not None
    assert (insurance.due_date, insurance.due_value) == (date(2026, 4, 1), None)
    assert (insurance.schedule.every, insurance.schedule.period) == (1, "year")
    assert insurance.schedule.fixed and insurance.schedule.anchor_date == date(2026, 4, 1)
    cleaning = reminder(3, "CVT cleaning")
    assert cleaning.schedule is not None
    assert (cleaning.schedule.every, cleaning.schedule.period) == (45, "day")
    assert (cleaning.due_date, cleaning.warn_days) == (date(2026, 7, 9), 30)
    assert cleaning.schedule.distance_value is None
    check = reminder(4, "Annual check")
    assert (check.due_date, check.schedule, check.warn_days) == (date(2027, 6, 7), None, None)

    planned = Reminder.objects.filter(due_date=None, due_value=None, schedule=None)
    assert planned.count() == len(known["scenarios"]["planned-work"]["planrecords"])
    assert {(p.title, p.notes) for p in planned} == {
        ("Renew insurance", ""), ("Braided brake line", "Compare prices first"),
    }  # fmt: skip
    for vehicle in report["imported"]:
        expected = known["vehicles"][vehicle["id"] - 1]["records"]
        counts = vehicle["records"]
        assert counts.get("reminder", {}).get("added", 0) == expected["reminderrecords"]
        finished = 1 if vehicle["id"] == 1 else 0
        assert counts.get("planned_work", {}).get("added", 0) == expected["planrecords"] - finished


def test_both_databases_give_the_same_care(import_: Import, people: tuple[User, User]) -> None:
    reports, rows = [], []
    for kind in KINDS:
        reports.append(import_(kind, *MAPPED, "--installation", kind))
        rows.append(care())
        Completion.objects.all().delete()
        Reminder.objects.all().delete()
    assert len(rows[0]) == 8
    assert rows[0] == rows[1]
    first, second = ([v["reminders"] for v in report["vehicles"]] for report in reports)
    assert first == second
    assert [f for f in reports[0]["findings"] if f["table"] == "reminderrecords"] == [
        f for f in reports[1]["findings"] if f["table"] == "reminderrecords"
    ]


@pytest.mark.parametrize("kind", KINDS)
def test_a_source_without_reminders_gets_none(
    import_: Import, people: tuple[User, User], kind: str
) -> None:
    report = import_(kind, *MAPPED_SPARSE, source="sparse")
    assert not Reminder.objects.exists() and not Schedule.objects.exists()
    assert report["vehicles"][0]["reminders"] == []


@pytest.mark.parametrize("kind", KINDS)
def test_what_is_left_matches_what_lubelogger_showed(
    import_: Import, people: tuple[User, User], kind: str
) -> None:
    """LubeLogger subtracts its highest stored reading and the day. A replaced meter included."""
    import_(kind, *MAPPED)
    source = litedb().documents
    compared = 0
    for record in source["reminderrecords"]:
        number = record["VehicleId"]
        if number == 5:  # Its meter fell without an explanation, and it is archived.
            continue
        highest = max(r["Mileage"] for t in MILEAGES for r in source[t] if r["VehicleId"] == number)
        vehicle = legacy(number)
        row = vehicle.reminders.filter(title=record["Description"]).exclude(
            due_date=None, due_value=None
        ).get()  # fmt: skip
        due = due_of(row, today=AS_OF, distance=vehicle_distance(vehicle))
        by_date, by_distance = record["Metric"] in (0, 2), record["Metric"] in (1, 2)
        assert due.days == ((record["Date"] - AS_OF).days if by_date else None)
        assert due.km == (record["Mileage"] - highest if by_distance else None)
        compared += 1
    assert compared == 5
    chain = reminder(2, "Replace chain set")
    due = due_of(chain, today=AS_OF, distance=vehicle_distance(legacy(2)))
    assert due.status is DueStatus.OVERDUE and due.km is not None and due.km < 0
    assert not due.at_most


# Nothing is done or paid


@pytest.mark.parametrize("kind", KINDS)
def test_nothing_is_completed_or_paid(
    import_: Import, people: tuple[User, User], browser: Browser, kind: str
) -> None:
    import_(kind, *MAPPED)
    assert not Reminder.objects.exclude(completed_at=None).exists()
    assert not Completion.objects.exists()
    assert not Reminder.objects.exclude(payment_category="").exists()
    # The plans' estimates of 4,750,000 and 1,850,000 are no visits or expenses of their own.
    known = facts("primary")["vehicles"][0]
    total = legacy(1).records.aggregate(total=Sum("total_amount"))["total"]
    assert total == sum(map(Decimal, known["cost"].values()))
    assert not Record.objects.filter(total_amount=4_750_000, occurred_at__year=2026).exists()
    assert not Reminder.objects.filter(title="Rear bumper repaint").exists()
    sign_in(browser, "sari")
    garage = legacy(1).garage_id
    rows = browser.get(f"garages/{garage}/reminders/").json()["reminders"]
    assert all(row["payment"] is None and row["completed_at"] is None for row in rows)


def test_a_finished_plan_is_reported_and_stays_in_the_archive(bring: Bring) -> None:
    result = bring()
    assert found(result, "planrecords")["finished_plan"] == [3]
    assert result.preview.vehicles[0].records[Destination.PLANNED_WORK] == 1
    fields = {f.name: f for f in result.preview.unsupported if f.table == "planrecords"}
    assert fields["Cost"].records == [1]
    assert fields["Cost"].rule.reason.startswith("An estimate.")
    assert fields["ReminderRecordIds"].records == [1]


# Owners and other garages


@pytest.mark.parametrize("kind", KINDS)
def test_only_the_owner_sees_and_changes_them(
    import_: Import, people: tuple[User, User], new_browser: Callable[[], Browser], kind: str
) -> None:
    import_(kind, *MAPPED)
    sari, budi = sign_in(new_browser(), "sari"), sign_in(new_browser(), "budi")
    mine, theirs = legacy(1).garage_id, legacy(3).garage_id
    rows = sari.get(f"garages/{mine}/reminders/").json()["reminders"]
    assert sorted(row["title"] for row in rows) == [
        "Annual check", "Braided brake line", "Oil change", "Renew insurance", "Renew insurance",
        "Replace chain set",
    ]  # fmt: skip
    assert [
        row["title"] for row in budi.get(f"garages/{theirs}/reminders/").json()["reminders"]
    ] == ["CVT cleaning"]
    assert budi.get(f"garages/{mine}/reminders/").status_code == 404
    path = f"garages/{mine}/reminders/{rows[0]['id']}/?version=1"
    assert budi.delete(path).status_code == 404
    assert new_browser().get(f"garages/{mine}/reminders/").status_code == 401
    assert Reminder.objects.count() == 8
    for garage in Garage.objects.all():
        assert not garage.reminders.exclude(vehicle__garage=garage).exists()


def test_other_garages_stay_as_they_are(bring: Bring, owner: User) -> None:
    other = ensure_personal_garage(owner)
    vehicle = Vehicle.objects.create(
        garage=other, name="Avanza", vehicle_class="car", powertrain="combustion"
    )
    kept = Reminder.objects.create(
        garage=other, vehicle=vehicle, client_id=uuid4(), title="Oil change", author=owner
    )
    before = Reminder.objects.filter(pk=kept.pk).values().get()
    bring()
    assert Reminder.objects.filter(garage=other).values().get() == before


def test_authors_are_known_or_stay_unknown(bring: Bring) -> None:
    bring()
    sari = User.objects.get(username="sari")
    assert set(legacy(1).reminders.values_list("author_id", flat=True)) == {None}
    assert set(legacy(2).reminders.values_list("author_id", flat=True)) == {sari.pk}


def test_devices_learn_about_them(bring: Bring, browser: Browser) -> None:
    bring()
    sign_in(browser, "budi")
    page = browser.get(f"garages/{legacy(3).garage_id}/changes/?limit=200").json()
    assert page["reminders_changed"]


# Archived vehicles


def test_reminders_of_an_archived_vehicle_stay_inactive(bring: Bring, browser: Browser) -> None:
    bring()
    ertiga = legacy(5)
    (old,) = ertiga.reminders.all()
    assert (old.title, old.due_date, old.completed_at) == ("Oil change", date(2022, 12, 1), None)
    sign_in(browser, "sari")
    path = f"garages/{ertiga.garage_id}/reminders/"
    assert str(old.pk) not in {r["id"] for r in browser.get(path).json()["reminders"]}
    # Restoring the vehicle is what brings them back, as for any other.
    set_archived(ertiga, actor=User.objects.get(username="sari"), archived=False)
    assert str(old.pk) in {r["id"] for r in browser.get(path).json()["reminders"]}


# Using what was imported


def visit(browser: Browser, vehicle: Vehicle, row: Reminder, day: str, km: str | None) -> Any:
    body = {
        "client_id": str(uuid4()), "vehicle_id": str(vehicle.pk), "description": row.title,
        "occurred_at": f"{day}T05:00:00Z", "maintenance": {"category": "service"},
        "completes": {"done_on": day, "reminder_ids": [str(row.pk)]},
    }  # fmt: skip
    if km:
        body["reading"] = {"entered_value": km, "entered_unit": "km"}
    return browser.post(f"garages/{vehicle.garage_id}/records/maintenance/", body)


def test_logging_the_work_moves_an_imported_schedule_once(bring: Bring, browser: Browser) -> None:
    """The author is unknown there, which must not get in the way."""
    bring()
    sign_in(browser, "sari")
    avanza, oil = legacy(1), reminder(1, "Oil change")
    answer = visit(browser, avanza, oil, "2026-07-10", "77000")
    assert answer.status_code == 201, answer.json()
    upcoming = reminder(1, "Oil change")
    assert (upcoming.due_date, upcoming.due_value) == (date(2027, 1, 10), Decimal(82000))
    # An import afterwards neither opens the old one again nor touches the new one.
    before = care()
    result = bring()
    assert care() == before
    assert not result.preview.vehicles[0].new_works


def test_a_fixed_schedule_keeps_its_day(bring: Bring, browser: Browser) -> None:
    bring()
    sign_in(browser, "sari")
    due = {"title": "Renew insurance", "completed_at": None, "due_date__isnull": False}
    assert visit(browser, legacy(1), legacy(1).reminders.get(**due), "2026-07-10", None)
    assert legacy(1).reminders.get(**due).due_date == date(2027, 4, 1)


# Once


@pytest.mark.parametrize("kinds", [KINDS, KINDS[::-1]])
def test_repeating_it_brings_back_nothing(
    import_: Import, people: tuple[User, User], kinds: tuple[str, str]
) -> None:
    import_(kinds[0], *MAPPED)
    sari, garage = User.objects.get(username="sari"), legacy(1).garage
    oil, chain, check = (
        reminder(1, "Oil change"), reminder(2, "Replace chain set"), reminder(4, "Annual check"),
    )  # fmt: skip
    delete_reminder(garage, oil.pk, 1, actor=sari)
    complete_reminder(garage, chain.pk, 1, actor=sari)
    changed = {"title": "Yearly check", "notes": "", "due_date": date(2027, 7, 1)}
    empty = dict.fromkeys(
        ("due_odometer", "repeat", "last_done", "warn_days", "warn_distance", "payment")
    )
    replace_reminder(garage, check.pk, 1, actor=sari, **changed, **empty)
    before = list(Reminder.objects.order_by("pk").values())
    schedules = list(Schedule.objects.order_by("pk").values())
    report = import_(kinds[1], *MAPPED)
    assert list(Reminder.objects.order_by("pk").values()) == before
    assert list(Schedule.objects.order_by("pk").values()) == schedules
    counts = report["imported"][0]["records"]["reminder"]
    assert counts == {"source": 2, "added": 0, "already_here": 1, "removed_here": 1}
    states = {
        r["id"]: r["state"] for r in report["vehicles"][0]["reminders"] if r["table"][0] == "r"
    }
    assert states == {1: "removed", 2: "here"}


def test_vehicles_imported_before_get_their_reminders(bring: Bring) -> None:
    """The version before this one brought records alone."""
    bring()
    expected = care()
    Reminder.objects.all().delete()
    Schedule.objects.all().delete()
    ImportedReminder.objects.all().delete()
    records = list(Record.objects.order_by("pk").values())
    result = bring(classes={}, purchased={}, currency=None, fuel_unit=None)
    assert care() == expected
    assert not result.added
    assert list(Record.objects.order_by("pk").values()) == records


@pytest.mark.parametrize("changes", [{"distance_unit": "mi"}, {"replaced": {2: None}}])
def test_later_reminders_need_the_choices_of_the_readings(
    bring: Bring, changes: dict[str, Any]
) -> None:
    """Otherwise they would be due at a distance that nobody meant."""
    bring()
    Reminder.objects.all().delete()
    ImportedReminder.objects.all().delete()
    with pytest.raises(importing.Unresolved) as caught:
        bring(**changes)
    assert set(problems(caught)) == {"other_choices"}
    assert not Reminder.objects.exists()


def test_a_deleted_vehicle_comes_back_with_them(bring: Bring, browser: Browser) -> None:
    bring()
    xsr = legacy(2)
    sign_in(browser, "sari")
    answer = browser.delete(f"garages/{xsr.garage_id}/vehicles/{xsr.pk}/")
    assert answer.status_code == 204
    assert ImportedReminder.objects.count() == 6
    bring()
    assert reminder(2, "Replace chain set").vehicle_id != xsr.pk
    assert ImportedReminder.objects.count() == 8


# All or nothing


@pytest.mark.parametrize("step", ["_save_reminders", "_verify_reminders"])
def test_a_failure_leaves_nothing(bring: Bring, monkeypatch: pytest.MonkeyPatch, step: str) -> None:
    real, calls = getattr(importing, step), []

    def fails_at_the_third(*args: Any) -> None:
        calls.append(1)
        if len(calls) == 3:
            raise RuntimeError("the power went out")
        real(*args)

    monkeypatch.setattr(importing, step, fails_at_the_third)
    with pytest.raises(RuntimeError):
        bring()
    for model in (Vehicle, Record, Reminder, Schedule, ImportedReminder):
        assert not model._default_manager.exists()


def test_a_reminder_stored_differently_takes_everything_back(
    bring: Bring, monkeypatch: pytest.MonkeyPatch
) -> None:
    real = importing._save_reminders

    def completes_one(origin: Any, rows: Any) -> None:
        real(origin, rows)
        Reminder.objects.filter(title="Oil change").update(completed_at=datetime.now(UTC))

    monkeypatch.setattr(importing, "_save_reminders", completes_one)
    with pytest.raises(importing.ImportFailed, match="reminderrecords was not stored as planned"):
        bring()
    assert not Vehicle.objects.exists() and not Reminder.objects.exists()


# Meters and units


def test_a_target_from_before_a_replacement_means_the_old_meter(bring: Bring) -> None:
    source = litedb()
    difference = int(source.documents["vehicles"][1]["OdometerDifference"])
    result = bring(change(source, 3, Mileage=difference - 500))
    chain = reminder(2, "Replace chain set")
    assert chain.due_value == difference - 500
    assert found(result)["old_meter_target"] == [3]
    swap = legacy(2).records.get(reading__meter_change=MeterChange.REPLACEMENT)
    assert chain.due_set_at is not None and chain.due_set_at < swap.occurred_at
    highest = max(
        r["Mileage"] for t in MILEAGES for r in source.documents[t] if r["VehicleId"] == 2
    )
    due = due_of(chain, today=AS_OF, distance=vehicle_distance(legacy(2)))
    assert due.km == difference - 500 - highest


def test_a_target_on_a_meter_nobody_read_stays_empty(bring: Bring) -> None:
    source = litedb()
    difference = int(source.documents["vehicles"][1]["OdometerDifference"])
    for table in MILEAGES:
        source.documents[table] = [
            r for r in source.documents[table]
            if r["VehicleId"] != 2 or r["Date"] >= date(2024, 5, 18)
        ]  # fmt: skip
    result = bring(change(source, 3, Mileage=difference - 500))
    chain = reminder(2, "Replace chain set")
    assert (chain.due_date, chain.due_value, chain.due_set_at) == (None, None, None)
    assert found(result)["lost_target"] == [3]
    assert result.preview.vehicles[1].adding[Destination.PLANNED_WORK] == 2


def test_a_target_ahead_names_the_new_meter(bring: Bring) -> None:
    source = litedb()
    difference = int(source.documents["vehicles"][1]["OdometerDifference"])
    result = bring(change(source, 3, Mileage=difference + 40_000))
    assert reminder(2, "Replace chain set").due_value == 40_000
    assert found(result)["new_meter_target"] == [3]


def test_an_unread_new_meter_leaves_the_target_on_the_old_one(bring: Bring) -> None:
    """The day is known, but the latest reading is still one of the old meter."""
    source = litedb()
    after = date(2026, 6, 30)
    bring(source, replaced={2: after})
    stored = next(r for r in source.documents["reminderrecords"] if r["Id"] == 3)["Mileage"]
    chain = reminder(2, "Replace chain set")
    assert chain.due_value == stored
    highest = max(
        r["Mileage"] for t in MILEAGES for r in source.documents[t] if r["VehicleId"] == 2
    )
    due = due_of(chain, today=AS_OF, distance=vehicle_distance(legacy(2)))
    assert due.km == stored - highest
    assert not ReadingDetail.objects.filter(
        record__vehicle=legacy(2), meter_change=MeterChange.REPLACEMENT
    ).exists()


def test_a_unit_is_asked_for_only_if_a_distance_needs_it(bring: Bring) -> None:
    source = litedb("sparse")
    for record in source.documents["servicerecords"]:
        record["Mileage"] = 0
    row = dict(litedb().documents["reminderrecords"][0]) | {"VehicleId": 1}
    source.documents["reminderrecords"] = [row]
    small: dict[str, Any] = {
        "people": {"rina": "sari"}, "vehicles": {}, "purchased": {}, "replaced": {},
        "currency": None, "fuel_unit": None, "distance_unit": None, "classes": {1: "motorcycle"},
    }  # fmt: skip
    with pytest.raises(importing.Unresolved) as caught:
        bring(source, **small)
    assert problems(caught) == ["no_distance_unit"]
    row |= {"Metric": 0}
    bring(source, **small)
    row |= {"Id": 2, "Metric": 1}
    bring(source, **(small | {"distance_unit": "mi"}))
    dated, far = Reminder.objects.order_by("created_at")
    assert (dated.due_date, dated.due_value) == (date(2026, 9, 11), None)
    assert (far.due_value, far.due_unit, far.due_km) == (Decimal(78031), "mi", Decimal("125578.7"))
    assert far.schedule is not None
    assert (far.schedule.distance_value, far.schedule.distance_unit) == (Decimal(5000), "mi")
    # Without any reading nobody can say how far it is, so it stays quiet.
    due = due_of(far, today=AS_OF, distance=vehicle_distance(legacy(1)))
    assert (due.status, due.km) == (DueStatus.ON_TRACK, None)


# Single conversions


def convert(table: str = "reminderrecords", *, hours: bool = False, **changes: Any) -> Any:
    record = {
        "Id": 7, "VehicleId": 1, "Date": date(2027, 1, 31), "Mileage": 40_000, "Metric": 2,
        "Description": "Oil", "Notes": "", "IsRecurring": True, "ReminderMonthInterval": 6,
        "ReminderMileageInterval": 5000, "CustomMonthInterval": 0, "CustomMonthIntervalUnit": 1,
        "CustomMileageInterval": 0,
    } | changes  # fmt: skip
    codes: set[str] = set()
    work = convert_work(table, record, hours=hours, note=lambda code, _: codes.add(code))
    return work, codes


def said(work: Work) -> tuple[Any, ...]:
    rule = work.rule
    repeats = rule and (rule.every, rule.period and str(rule.period.value), rule.distance)
    return work.due_date, work.shown, repeats


DAY = date(2027, 1, 31)


@pytest.mark.parametrize(
    ("changes", "expected", "codes"),
    [
        ({}, (DAY, 40_000, (6, "month", 5000)), set()),
        ({"ReminderMonthInterval": 24}, (DAY, 40_000, (2, "year", 5000)), set()),
        ({"Metric": 0}, (DAY, None, (6, "month", None)), {"unused_target"}),
        ({"Metric": 1}, (None, 40_000, (None, None, 5000)), {"unused_target"}),
        (
            {"ReminderMonthInterval": 0, "CustomMonthInterval": 5, "ReminderMileageInterval": 0,
             "CustomMileageInterval": 2500},
            (DAY, 40_000, (5, "month", 2500)), set(),
        ),
        # No distance to begin with. The next visit supplies it.
        ({"Mileage": 0}, (DAY, None, (6, "month", 5000)), {"no_reading"}),
        # Rules that the app does not have. What is known of the next time stays.
        ({"ReminderMonthInterval": 0}, (DAY, 40_000, None), {"unsupported_rule"}),
        ({"ReminderMileageInterval": 0}, (DAY, 40_000, None), {"unsupported_rule"}),
        (
            {"ReminderMonthInterval": 0, "CustomMonthInterval": 3, "CustomMonthIntervalUnit": 9},
            (DAY, 40_000, None), {"unsupported_rule"},
        ),
        ({"ReminderMonthInterval": 1.5}, (DAY, 40_000, None), {"unsupported_rule"}),
        ({"ReminderMileageInterval": Decimal("2.5")}, (DAY, 40_000, None), {"unsupported_rule"}),
        ({"ReminderMonthInterval": "Fortnightly"}, (DAY, 40_000, None), {"unsupported_rule"}),
        (
            {"ReminderMonthInterval": 0, "CustomMonthInterval": 40_000,
             "CustomMonthIntervalUnit": 2},
            (DAY, 40_000, None), {"unsupported_rule"},
        ),
        (
            {"ReminderMonthInterval": 0, "CustomMonthInterval": 1095,
             "CustomMonthIntervalUnit": 2},
            (DAY, 40_000, (1095, "day", 5000)), {"long_interval"},
        ),
        ({"Metric": 0, "Date": None, "Mileage": 0}, (None, None, None),
         {"no_date", "unsupported_rule", "no_target"}),
        ({"Metric": 1, "Date": None, "Mileage": -5, "IsRecurring": False}, (None, None, None),
         {"bad_reading", "no_target"}),
        ({"Metric": 7}, (None, None, None), {"unsupported_rule", "no_target"}),
        ({"hours": True}, (DAY, None, (6, "month", None)), {"engine_hours"}),
        ({"hours": True, "Metric": 1}, (None, None, None), {"engine_hours", "no_target"}),
    ],
)  # fmt: skip
def test_rules_are_kept_or_flagged(
    changes: dict[str, Any], expected: tuple[Any, ...], codes: set[str]
) -> None:
    work, noted = convert(**changes)
    assert said(work) == expected
    assert noted == codes
    planned = expected == (None, None, None)
    assert work.target is (Destination.PLANNED_WORK if planned else Destination.REMINDER)


def test_warnings_begin_at_the_first_level() -> None:
    work, codes = convert(UseCustomThresholds=True, CustomThresholds="unreadable")
    assert (work.warn_days, work.warn_distance, codes) == (None, None, {"unsupported_warning"})
    levels = {"UrgentDays": 14, "VeryUrgentDays": 3, "UrgentDistance": 750,
              "VeryUrgentDistance": 50}  # fmt: skip
    work, codes = convert(UseCustomThresholds=True, CustomThresholds=levels)
    assert (work.warn_days, work.warn_distance, codes) == (14, 750, set())
    work, _ = convert(CustomThresholds=levels)  # Set once, and then turned off.
    assert (work.warn_days, work.warn_distance) == (None, None)
    work, codes = convert(UseCustomThresholds=True, CustomThresholds={"UrgentDays": 5000})
    assert (work.warn_days, codes) == (None, {"unsupported_warning"})


def test_texts_are_kept_whole() -> None:
    work, codes = convert("planrecords", Description="x" * 201, Notes="Second line\0")
    assert work.title == "x" * 199 + "…"
    assert work.notes == "x" * 201 + "\n\nSecond line"
    assert codes == {"too_long"}
    work, codes = convert("planrecords", Description="  ", Notes="n" * 5001)
    assert (work.title, len(work.notes), codes) == ("Plan 7", 5001, {"no_name", "long_notes"})


def test_the_report_names_what_to_compare(import_: Import, people: tuple[User, User]) -> None:
    text = import_("postgresql", *MAPPED, text=True)
    assert (
        "Reminder 1: due 2026-09-11 or at 78,031 km, then every 6 months or 5,000 km from when it "
        "was done." in text
    )
    assert "Reminder 2: due 2026-04-01, then every 1 year from the last target." in text
    assert "Reminder 6: due 2022-12-01. Inactive while the vehicle is archived." in text
    assert "Plan 2: no date or distance." in text
    for private in ("4750000", "4,750,000", "Compare prices first", "Braided"):
        assert private not in text
