"""Work and payments that complete a reminder: once, atomically, and correctable afterwards."""

from collections.abc import Callable
from datetime import UTC, date, datetime
from decimal import Decimal
from typing import Any
from unittest.mock import patch
from uuid import UUID, uuid4

import pytest
from django.db import IntegrityError, transaction
from django.db.models import Sum

from apps.accounts.models import User
from apps.care import services as care_services
from apps.care.completion import following_id
from apps.care.models import Completion, Outcome, Reminder, Schedule
from apps.garages.models import Garage, Role
from apps.garages.services import ensure_personal_garage
from apps.records.maintenance import NewMaintenanceSerializer, create_maintenance
from apps.records.models import Record
from apps.sync.models import Change
from apps.vehicles.models import Vehicle
from apps.vehicles.services import set_archived

from .conftest import PASSWORD, Browser
from .test_care import act, care, one, reminder
from .test_corrections import replace
from .test_records import add_vehicle, at_once, reading, readings, timeline
from .test_schedules import FAR, YEARLY, details, km, schedule

pytestmark = pytest.mark.django_db
Row = dict[str, Any]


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


def visit(vehicle: Vehicle, *reminders: Row, on: str = "2026-12-29", **changes: Any) -> Row:
    body = {
        "client_id": str(uuid4()),
        "vehicle_id": str(vehicle.pk),
        "occurred_at": f"{on}T07:00:00Z",
        "description": "Oil change",
        "maintenance": {"category": "service"},
        **changes,
    }
    if reminders:
        body["completes"] = {"done_on": on, "reminder_ids": [row["id"] for row in reminders]}
    return body


def log(browser: Browser, garage: Garage, body: Row) -> Any:
    kind = "expenses" if "expense" in body else "maintenance"
    return browser.post(f"{timeline(garage)}{kind}/", body)


def correct(browser: Browser, garage: Garage, saved: Row, body: Row) -> Any:
    kind = saved["record_type"]
    url = f"{timeline(garage)}{saved['id']}/?version={saved['version']}"
    return replace(browser, url, {kind: body})


def listed(browser: Browser, garage: Garage) -> list[Row]:
    rows: list[Row] = browser.get(care(garage)).json()["reminders"]
    return rows


def number(row: Row) -> str | None:
    due = row["due_odometer"]
    return None if due is None else str(due["odometer_km"])


def outcomes(saved: Row) -> list[str]:
    return [row["outcome"] for row in saved["completes"]["reminders"]]


def known(vehicle: Vehicle, **changes: Any) -> Row:
    """A schedule due at 20,000 km, whatever came before."""
    values = {"last_done": None, "repeat": FAR, "due_odometer": km("20000"), **changes}
    return schedule(vehicle, **values)


@pytest.mark.parametrize(("fixed", "expected"), [(False, "24500.0"), (True, "25000.0")])
def test_early_work_moves_the_schedule_once(
    mine: Browser, garage: Garage, xsr: Vehicle, fixed: bool, expected: str
) -> None:
    body = known(xsr, repeat=FAR | {"fixed": fixed}, notes="Keep the filter", warn_days=9)
    oil = mine.post(care(garage), body).json()
    logged = visit(xsr, oil, reading=km("19500"))
    saved = log(mine, garage, logged)
    assert saved.status_code == 201
    assert saved.json()["completes"] == {
        "done_on": "2026-12-29",
        "reminders": [{"reminder_id": oil["id"], "title": "Oil change", "outcome": "completed"}],
    }
    [upcoming] = listed(mine, garage)
    assert number(upcoming) == expected
    assert UUID(upcoming["id"]) == following_id(UUID(oil["id"]))
    for name in ("title", "notes", "warn_days", "payment", "vehicle_id"):
        assert upcoming[name] == oil[name]
    assert upcoming["repeat"] == oil["repeat"]

    # The answer was lost. The same request again changes nothing.
    again = log(mine, garage, logged)
    assert (again.status_code, again.json()) == (200, saved.json())
    assert listed(mine, garage) == [upcoming]
    assert mine.get(timeline(garage)).json()["records"] == [saved.json()]
    for change in (
        {"completes": None},
        {"completes": {"done_on": "2026-12-30", "reminder_ids": [oil["id"]]}},
        {"completes": {"done_on": "2026-12-29", "reminder_ids": [str(uuid4())]}},
    ):
        refused = log(mine, garage, logged | change)
        assert (refused.status_code, refused.json()["code"]) == (409, "conflict")
    assert Reminder.objects.count() == 2


@pytest.mark.parametrize(("fixed", "expected"), [(False, "24500.0"), (True, "25000.0")])
def test_missing_mileage_waits_and_a_correction_supplies_it_once(
    mine: Browser, garage: Garage, xsr: Vehicle, fixed: bool, expected: str
) -> None:
    # A reading from the day before must never stand in for the one nobody noted.
    near = reading(xsr, entered_value="19480", occurred_at="2026-12-28T07:00:00Z")
    assert mine.post(readings(garage), near).status_code == 201
    rule = YEARLY | FAR | {"fixed": fixed}
    oil = mine.post(care(garage), known(xsr, repeat=rule, due_date="2027-01-15")).json()
    body = visit(xsr, oil)
    saved = log(mine, garage, body).json()
    [waiting] = listed(mine, garage)
    due = "2028-01-15" if fixed else "2027-12-29"
    assert (waiting["due_date"], waiting["due_odometer"]) == (due, None)

    # A newer reading on its own does not help either.
    mine.post(readings(garage), reading(xsr, entered_value="19700"))
    assert listed(mine, garage) == [waiting]

    body["reading"] = km("19500")
    fixed_up = correct(mine, garage, saved, body)
    assert (fixed_up.status_code, outcomes(fixed_up.json())) == (200, ["completed"])
    [supplied] = listed(mine, garage)
    assert (supplied["id"], supplied["due_date"], number(supplied)) == (
        waiting["id"],
        due,
        expected,
    )
    # The correction again, or the first submission again, advances nothing.
    assert correct(mine, garage, saved, body).status_code == 409
    assert log(mine, garage, visit(xsr, oil) | {"client_id": body["client_id"]}).status_code == 409
    assert listed(mine, garage) == [supplied]
    # Taking the reading out makes it wait again.
    del body["reading"]
    assert correct(mine, garage, fixed_up.json(), body).status_code == 200
    [again] = listed(mine, garage)
    assert (again["due_date"], again["due_odometer"]) == (due, None)
    assert Reminder.objects.count() == 2


def test_a_correction_follows_the_day_but_never_overrules_the_owner(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    oil = mine.post(care(garage), schedule(xsr)).json()
    body = visit(xsr, oil, reading=km("23000"))
    saved = log(mine, garage, body).json()
    # An app from before this leaves out what it does not know. The link stays, a day earlier.
    body["occurred_at"] = "2026-12-28T07:00:00Z"
    del body["completes"]
    saved = correct(mine, garage, saved, body).json()
    assert saved["completes"]["done_on"] == "2026-12-28"
    [upcoming] = listed(mine, garage)
    assert (upcoming["due_date"], number(upcoming)) == ("2027-12-28", "28000.0")
    assert upcoming["repeat"]["anchor_date"] == "2026-12-28"

    # Their own number stays. The date they left alone still follows.
    moved = details(upcoming, due_odometer=km("27000"))
    assert replace(mine, one(garage, upcoming), moved).status_code == 200
    body |= {"occurred_at": "2026-12-27T07:00:00Z", "reading": km("22000")}
    body["completes"] = {"done_on": "2026-12-27", "reminder_ids": [oil["id"]]}
    saved = correct(mine, garage, saved, body).json()
    [upcoming] = listed(mine, garage)
    assert (upcoming["due_date"], number(upcoming)) == ("2027-12-27", "27000.0")

    # Once the next one is done as well, an old correction moves nothing.
    later = log(mine, garage, visit(xsr, upcoming, reading=km("26000"))).json()
    before = listed(mine, garage)
    assert outcomes(later) == ["completed"]
    body["reading"] = km("21000")
    assert correct(mine, garage, saved, body).status_code == 200
    assert listed(mine, garage) == before


def test_a_correction_can_link_and_unlink(mine: Browser, garage: Garage, xsr: Vehicle) -> None:
    oil = mine.post(care(garage), schedule(xsr)).json()
    body = visit(xsr, reading=km("23000"))
    saved = log(mine, garage, body).json()
    assert saved["completes"] is None
    body["completes"] = {"done_on": "2026-12-29", "reminder_ids": [oil["id"]]}
    saved = correct(mine, garage, saved, body).json()
    assert outcomes(saved) == ["completed"]
    assert number(listed(mine, garage)[0]) == "28000.0"
    body["completes"] = None
    assert correct(mine, garage, saved, body).json()["completes"] is None
    [back] = listed(mine, garage)
    assert {k: v for k, v in back.items() if k not in ("version", "updated_at")} == {
        k: v for k, v in oil.items() if k not in ("version", "updated_at")
    }


def test_an_early_renewal_keeps_its_date_and_counts_once_paid(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    payment = {"category": "insurance", "label": "", "total_amount": "1250000", "currency": "IDR"}
    body = schedule(
        xsr,
        title="Pay insurance",
        repeat=YEARLY,
        last_done=None,
        due_date="2027-01-15",
        payment=payment,
    )
    due = mine.post(care(garage), body)
    assert due.status_code == 201
    row = due.json()
    assert row["repeat"]["fixed"], "renewals keep their date unless someone says otherwise"
    assert row["payment"] == payment | {"total_amount": "1250000.000"}
    assert mine.post(care(garage), body).json() == row
    other = {"payment": payment | {"total_amount": "1"}}
    assert mine.post(care(garage), body | other).status_code == 409
    # Nothing has been paid, so nothing counts and no currency is settled.
    assert not Record.objects.exists()
    garage.refresh_from_db()
    assert not garage.currency_locked

    money = {"total_amount": "1300000", "currency": "IDR"}
    paid = visit(xsr, row, **money, expense={"category": "insurance"})
    del paid["maintenance"], paid["description"]
    saved = log(mine, garage, paid)
    assert (saved.status_code, outcomes(saved.json())) == (201, ["completed"])
    assert log(mine, garage, paid).status_code == 200
    [upcoming] = listed(mine, garage)
    assert (upcoming["due_date"], upcoming["payment"]) == ("2028-01-15", row["payment"])
    assert Record.objects.aggregate(total=Sum("total_amount"))["total"] == Decimal(1300000)
    changed = paid | {"completes": None}
    assert log(mine, garage, changed).status_code == 409


@pytest.mark.parametrize(
    ("payment", "fixed"),
    [
        ({"category": "registration_tax"}, True),
        ({"category": "parking"}, False),
        (None, False),
    ],
)
def test_only_renewals_default_to_fixed_dates(
    mine: Browser, garage: Garage, xsr: Vehicle, payment: Row | None, fixed: bool
) -> None:
    row = mine.post(care(garage), schedule(xsr, payment=payment)).json()
    assert row["repeat"]["fixed"] is fixed
    chosen = schedule(xsr, payment=payment, repeat=YEARLY | {"fixed": not fixed})
    assert mine.post(care(garage), chosen).json()["repeat"]["fixed"] is not fixed


@pytest.mark.parametrize(
    ("payment", "code"),
    [
        ({"category": "fuel"}, "invalid"),
        ({"label": "No category"}, "invalid"),
        ({"category": "fines", "total_amount": "5"}, "invalid"),
        ({"category": "fines", "currency": "IDR"}, "invalid"),
        ({"category": "fines", "total_amount": "-5", "currency": "IDR"}, "invalid"),
        ({"category": "fines", "total_amount": "5", "currency": "USD"}, "currency_mismatch"),
    ],
)
def test_impossible_payments_are_refused(
    mine: Browser, garage: Garage, xsr: Vehicle, payment: Row, code: str
) -> None:
    refused = mine.post(care(garage), schedule(xsr, payment=payment))
    assert refused.json()["code"] == code
    assert not Reminder.objects.exists()


def test_one_visit_completes_several_and_a_one_off_simply_closes(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    oil = mine.post(care(garage), schedule(xsr)).json()
    squeal = mine.post(
        care(garage), schedule(xsr, title="Look into the squeal", repeat=None, last_done=None)
    ).json()
    saved = log(mine, garage, visit(xsr, oil, squeal, oil, reading=km("23000"))).json()
    assert outcomes(saved) == ["completed", "completed"]
    assert [row["title"] for row in listed(mine, garage)] == ["Oil change"]
    # Removing the visit brings both back as they were.
    assert mine.delete(f"{timeline(garage)}{saved['id']}/?version=1").status_code == 204
    back = listed(mine, garage)
    assert [(row["id"], row["due_date"], number(row)) for row in back] == [
        (row["id"], row["due_date"], number(row)) for row in (oil, squeal)
    ]
    assert not Completion.objects.exists()
    # And the work can be logged again, under another ID.
    assert outcomes(log(mine, garage, visit(xsr, oil)).json()) == ["completed"]


def test_undo_keeps_what_the_owner_did_since(mine: Browser, garage: Garage, xsr: Vehicle) -> None:
    oil = mine.post(care(garage), schedule(xsr)).json()
    saved = log(mine, garage, visit(xsr, oil, reading=km("23000"))).json()
    [upcoming] = listed(mine, garage)
    kept = replace(mine, one(garage, upcoming), details(upcoming, title="Oil and filter")).json()
    assert mine.delete(f"{timeline(garage)}{saved['id']}/?version=1").status_code == 204
    assert listed(mine, garage) == [kept]

    # A deleted schedule does not return with an old visit either.
    saved = log(mine, garage, visit(xsr, kept, reading=km("23000"))).json()
    [upcoming] = listed(mine, garage)
    assert mine.delete(one(garage, upcoming)).status_code == 204
    assert mine.delete(f"{timeline(garage)}{saved['id']}/?version=1").status_code == 204
    assert listed(mine, garage) == []


def test_a_second_record_of_the_same_work_is_kept_and_explained(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    oil = mine.post(care(garage), schedule(xsr)).json()
    first = log(mine, garage, visit(xsr, oil, reading=km("23000"))).json()
    second = log(mine, garage, visit(xsr, oil, on="2026-12-28", reading=km("22900"))).json()
    assert (outcomes(first), outcomes(second)) == (["completed"], ["already_done"])
    [upcoming] = listed(mine, garage)
    assert number(upcoming) == "28000.0"
    cursor = mine.get(f"garages/{garage.pk}/changes/").json()["cursor"]

    # The owner removes the duplicate that had completed it. The other one takes over.
    assert mine.delete(f"{timeline(garage)}{first['id']}/?version=1").status_code == 204
    [taken] = listed(mine, garage)
    assert (taken["id"], number(taken), taken["due_date"]) == (
        upcoming["id"],
        "27900.0",
        "2027-12-28",
    )
    page = mine.get(f"garages/{garage.pk}/changes/?cursor={cursor}").json()
    assert page["reminders_changed"]
    [other] = page["records"]
    assert (other["client_id"], outcomes(other)) == (second["client_id"], ["completed"])
    # Nobody is left after that one, so the work is open again.
    assert mine.delete(f"{timeline(garage)}{second['id']}/?version=1").status_code == 204
    assert [row["id"] for row in listed(mine, garage)] == [oil["id"]]


def test_a_reminder_that_is_gone_never_stops_a_record(
    mine: Browser, garage: Garage, xsr: Vehicle, new_browser: Callable[[], Browser]
) -> None:
    oil = mine.post(care(garage), schedule(xsr)).json()
    assert mine.delete(one(garage, oil)).status_code == 204
    saved = log(mine, garage, visit(xsr, oil))
    assert (saved.status_code, outcomes(saved.json())) == (201, ["gone"])
    # Someone else's reminder looks exactly like one that never existed.
    User.objects.create_user("budi", PASSWORD)
    budi = new_browser()
    budi.login("budi")
    theirs = ensure_personal_garage(User.objects.get(username="budi"))
    foreign = budi.post(care(theirs), schedule(add_vehicle(theirs, "Vario"))).json()
    answer = log(mine, garage, visit(xsr, foreign)).json()
    assert answer["completes"]["reminders"] == [
        {"reminder_id": foreign["id"], "title": "", "outcome": "gone"}
    ]
    assert listed(budi, theirs) == [foreign]


def test_impossible_completions_save_nothing(mine: Browser, garage: Garage, xsr: Vehicle) -> None:
    oil = mine.post(care(garage), schedule(xsr)).json()
    avanza = add_vehicle(garage, "Avanza")
    good = visit(xsr, oil)
    for change in (
        {"vehicle_id": str(avanza.pk)},
        {"completes": {"done_on": "2026-12-20", "reminder_ids": [oil["id"]]}},
        {"completes": {"done_on": "2026-12-29", "reminder_ids": []}},
        {"completes": {"reminder_ids": [oil["id"]]}},
        {
            "occurred_at": "2999-01-01T07:00:00Z",
            "completes": {"done_on": "2999-01-01", "reminder_ids": [oil["id"]]},
        },
    ):
        refused = log(mine, garage, good | change)
        assert refused.status_code == 400
        assert any(name.startswith("completes") for name in refused.json()["field_errors"])
    assert not Record.objects.exists()
    assert listed(mine, garage) == [oil]


def test_only_writers_complete_and_an_archived_vehicle_refuses(
    mine: Browser, garage: Garage, xsr: Vehicle, sari: User
) -> None:
    oil = mine.post(care(garage), schedule(xsr)).json()
    set_archived(xsr, actor=sari, archived=True)
    assert log(mine, garage, visit(xsr, oil)).json()["code"] == "vehicle_archived"
    set_archived(xsr, actor=sari, archived=False)
    garage.memberships.filter(user=sari).update(role=Role.VIEWER)
    assert log(mine, garage, visit(xsr, oil)).status_code == 403
    assert listed(mine, garage) == [oil]


def test_a_failure_on_the_way_leaves_neither_half(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    oil = mine.post(care(garage), schedule(xsr)).json()
    paid = visit(xsr, oil, total_amount="100", currency="IDR", reading=km("23000"))
    with (
        patch("apps.care.completion._set_mark", side_effect=RuntimeError("stop")),
        pytest.raises(RuntimeError, match="stop"),
    ):
        log(mine, garage, paid)
    assert not Record.objects.exists()
    assert listed(mine, garage) == [oil]
    garage.refresh_from_db()
    assert not garage.currency_locked
    # The same for a correction that would move the next one.
    saved = log(mine, garage, paid).json()
    before = listed(mine, garage)
    with (
        patch("apps.care.completion._set_mark", side_effect=RuntimeError("stop")),
        pytest.raises(RuntimeError, match="stop"),
    ):
        correct(mine, garage, saved, paid | {"reading": km("22000")})
    assert mine.get(timeline(garage)).json()["records"] == [saved]
    assert listed(mine, garage) == before


def test_a_device_completes_the_next_one_before_it_has_seen_it(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    """Two weekly jobs logged offline arrive together, in order."""
    weekly = {"every": 1, "period": "week"}
    last = {"date": "2026-12-08", "at": "2026-12-08T07:00:00Z"}
    chain = mine.post(care(garage), schedule(xsr, repeat=weekly, last_done=last)).json()
    unseen = {"id": str(following_id(UUID(chain["id"])))}
    for row, day in ((chain, "2026-12-15"), (unseen, "2026-12-22")):
        assert outcomes(log(mine, garage, visit(xsr, row, on=day)).json()) == ["completed"]
    assert [row["due_date"] for row in listed(mine, garage)] == ["2026-12-29"]
    # Past ones stay with their schedule, and leave with their vehicle.
    assert Schedule.objects.get().occurrences.count() == 3
    assert mine.delete(f"garages/{garage.pk}/vehicles/{xsr.pk}/").status_code == 204
    assert not Completion.objects.exists()


def test_a_device_with_an_expired_cursor_completes_once_and_gets_all_of_care_back(
    mine: Browser, garage: Garage, xsr: Vehicle
) -> None:
    oil = mine.post(care(garage), known(xsr)).json()
    paused = mine.post(care(garage), known(xsr, title="Chain service")).json()
    assert act(mine, garage, paused, "pause", {"paused": True}).status_code == 200
    once = mine.post(care(garage), reminder(xsr, title="Brake pads")).json()
    unscheduled = reminder(xsr, title="Compare tires", due_date=None, due_odometer=None)
    plan = mine.post(care(garage), unscheduled).json()
    changes = f"garages/{garage.pk}/changes/"
    old = mine.get(changes).json()["cursor"]
    # A restored database continues with positions the device has never seen.
    Change.objects.filter(garage=garage).delete()
    for model in (Vehicle, Reminder):
        for row in model.objects.filter(garage=garage):
            row.save()

    # The device sends first, and the first answer gets lost.
    logged = visit(xsr, oil, reading=km("19500"))
    assert [log(mine, garage, logged).status_code for _ in range(2)] == [201, 200]
    assert mine.get(f"{changes}?cursor={old}").json()["code"] == "cursor_expired"
    records: list[str] = []
    cursor, changed = "", False
    while True:
        page = mine.get(f"{changes}?limit=2{cursor}").json()
        records += [row["client_id"] for row in page["records"]]
        changed |= page["reminders_changed"]
        cursor = f"&cursor={page['cursor']}"
        if not page["more"]:
            break
    assert (set(records), changed) == ({logged["client_id"]}, True)
    rows = {row["title"]: row for row in listed(mine, garage)}
    assert set(rows) == {"Oil change", "Chain service", "Brake pads", "Compare tires"}
    assert (rows["Oil change"]["id"], number(rows["Oil change"])) == (
        str(following_id(UUID(oil["id"]))),
        "24500.0",
    )
    assert rows["Chain service"]["repeat"]["paused_at"]
    assert (rows["Brake pads"]["id"], rows["Compare tires"]["id"]) == (once["id"], plan["id"])
    # A third attempt, long after the replay, still changes nothing.
    assert log(mine, garage, logged).status_code == 200
    assert Completion.objects.count() == 1
    assert {row["title"]: row for row in listed(mine, garage)} == rows


def test_pausing_and_marking_done_go_along(mine: Browser, garage: Garage, xsr: Vehicle) -> None:
    oil = mine.post(care(garage), schedule(xsr)).json()
    paused = act(mine, garage, oil, "pause", {"paused": True}).json()
    assert outcomes(log(mine, garage, visit(xsr, paused)).json()) == ["completed"]
    [upcoming] = listed(mine, garage)
    assert upcoming["repeat"]["paused_at"] == paused["repeat"]["paused_at"]
    once = mine.post(care(garage), schedule(xsr, repeat=None, last_done=None)).json()
    assert act(mine, garage, once, "complete").status_code == 200
    late = log(mine, garage, visit(xsr, once)).json()
    assert outcomes(late) == ["already_done"]
    # Nothing here had completed it, so removing the record reopens nothing.
    assert mine.delete(f"{timeline(garage)}{late['id']}/?version=1").status_code == 204
    assert listed(mine, garage) == [upcoming]


@pytest.mark.django_db(transaction=True)
def test_two_submissions_against_one_occurrence(garage: Garage, xsr: Vehicle, sari: User) -> None:
    oil = planned(garage, xsr, sari)

    def submit() -> Callable[[], tuple[Record, bool]]:
        data = NewMaintenanceSerializer(data=visit(xsr, {"id": str(oil.pk)}, reading=km("19500")))
        data.is_valid(raise_exception=True)
        return lambda: create_maintenance(garage, actor=sari, **data.validated_data)

    results = at_once([submit() for _ in range(5)])
    assert [created for _, created in results] == [True] * 5
    found = sorted(Completion.objects.values_list("outcome", flat=True))
    assert found == [Outcome.ALREADY_DONE] * 4 + [Outcome.COMPLETED]
    upcoming = Reminder.objects.get(completed_at=None)
    assert (upcoming.due_value, Reminder.objects.count()) == (Decimal("24500.0"), 2)


@pytest.mark.django_db(transaction=True)
def test_retries_and_a_change_at_the_same_moment(garage: Garage, xsr: Vehicle, sari: User) -> None:
    oil = planned(garage, xsr, sari)
    data = NewMaintenanceSerializer(data=visit(xsr, {"id": str(oil.pk)}, reading=km("19500")))
    data.is_valid(raise_exception=True)

    def submit() -> tuple[Record, bool]:
        return create_maintenance(garage, actor=sari, **data.validated_data)

    def delete() -> None:
        care_services.delete_reminder(garage, oil.pk, oil.version, actor=sari)

    results = at_once([submit, submit, submit, delete])
    saved = [result for result in results if isinstance(result, tuple)]
    assert sorted(created for _, created in saved) == [False, False, True]
    row = Completion.objects.get()
    remaining = Reminder.objects.filter(completed_at=None).count()
    # Whoever came first wins as a whole.
    assert (row.outcome, remaining) in ((Outcome.COMPLETED, 1), (Outcome.GONE, 0))


def planned(garage: Garage, vehicle: Vehicle, actor: User) -> Reminder:
    rule = {"every": None, "period": None, "fixed": False}
    reminder, _ = care_services.create_reminder(
        garage,
        actor=actor,
        client_id=uuid4(),
        vehicle_id=vehicle.pk,
        title="Oil change",
        notes="",
        due_date=None,
        due_odometer={"entered_value": Decimal(20000), "entered_unit": "km"},
        repeat=rule | {"distance": {"entered_value": Decimal(5000), "entered_unit": "km"}},
        last_done=None,
        warn_days=None,
        warn_distance=None,
        payment=None,
    )
    return reminder


def test_the_database_lets_one_record_complete_it(garage: Garage, xsr: Vehicle, sari: User) -> None:
    oil = planned(garage, xsr, sari)

    def completes(**values: Any) -> Completion:
        record = Record.objects.create(
            garage=garage,
            vehicle=xsr,
            author=sari,
            client_id=uuid4(),
            record_type="maintenance",
            occurred_at=datetime(2026, 12, 29, tzinfo=UTC),
        )
        return Completion.objects.create(
            **{
                "record": record,
                "reminder": oil,
                "occurrence_id": oil.pk,
                "done_on": date(2026, 12, 29),
                "outcome": Outcome.COMPLETED,
                **values,
            }
        )

    first = completes()
    completes(outcome=Outcome.ALREADY_DONE)
    wrong: list[Row] = [{}, {"outcome": "maybe"}, {"record": first.record, "outcome": "gone"}]
    for values in wrong:
        with pytest.raises(IntegrityError), transaction.atomic():
            completes(**values)
    payments: list[Row] = [
        {"payment_label": "x"},
        {"payment_category": "fuel"},
        {"payment_category": "fines", "payment_amount": 5},
        {"payment_category": "fines", "payment_currency": "IDR"},
        {"payment_category": "fines", "payment_amount": -5, "payment_currency": "IDR"},
    ]
    for values in payments:
        with pytest.raises(IntegrityError), transaction.atomic():
            Reminder.objects.filter(pk=oil.pk).update(**values)
