"""The rules behind Care. The Dart client reads the same examples."""

import json
from datetime import UTC, date, datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from typing import Any
from uuid import UUID

import pytest

from apps.care.completion import following, following_id
from apps.care.due import DueStatus, measure_due
from apps.care.recurrence import Mark, Period, Rule
from apps.records.distance import Observation, VehicleDistance, measure
from apps.records.models import MeterChange, ReadingUnit

FIXTURES = Path(__file__).parents[2] / "fixtures" / "calculations"
DUE = json.loads((FIXTURES / "reminder_due.json").read_text())["cases"]
NEXT = json.loads((FIXTURES / "schedule_next.json").read_text())["cases"]
COMPLETED = json.loads((FIXTURES / "completion_next.json").read_text())


def rule(data: dict[str, Any] | None) -> Rule | None:
    if data is None:
        return None
    distance = data.get("distance")
    return Rule(
        every=data.get("every"),
        period=Period(data["period"]) if "period" in data else None,
        distance=Decimal(distance["value"]) if distance else None,
        unit=ReadingUnit(distance["unit"]) if distance else None,
        fixed=data.get("fixed", False),
    )


def mark(data: dict[str, str] | None) -> Mark | None:
    if data is None:
        return None
    at = datetime.fromisoformat(data.get("set_at", "2026-12-01T00:00:00Z"))
    return Mark(Decimal(data["value"]), ReadingUnit(data["unit"]), at)


def travelled(rows: list[dict[str, str]]) -> VehicleDistance:
    return measure(
        Observation.entered(
            row["id"],
            datetime.fromisoformat(row["at"]),
            Decimal(row["value"]),
            row["unit"],
            row.get("change", MeterChange.NONE),
            Decimal(row["end"]) if "end" in row else None,
        )
        for row in rows
    )


def day(iso: str | None) -> date | None:
    return date.fromisoformat(iso) if iso else None


@pytest.mark.parametrize("example", DUE, ids=lambda example: example["name"])
def test_what_makes_work_due(example: dict[str, Any]) -> None:
    ahead = example.get("warn_distance")
    stale_after = {"stale_after": example["stale_after"]} if "stale_after" in example else {}
    due = measure_due(
        today=date.fromisoformat(example["today"]),
        distance=travelled(example["readings"]),
        due_date=day(example.get("date")),
        mark=mark(example.get("odometer")),
        rule=rule(example.get("repeat")),
        warn_days=example.get("warn_days"),
        warn_km=ReadingUnit(ahead["unit"]).to_km(Decimal(ahead["value"])) if ahead else None,
        **stale_after,
    )
    assert due.status == example["status"]
    assert due.days == example["days"]
    assert due.km == (None if example["km"] is None else Decimal(example["km"]))
    counts = [name for name in ("date", "distance") if getattr(due, f"{name}_counts")]
    assert counts == example["counts"]
    assert due.at_most == example.get("at_most", False)
    if "stale" in example:
        assert (due.reading_days, due.stale) == (example["reading_days"], example["stale"])


@pytest.mark.parametrize("example", NEXT, ids=lambda example: example["name"])
def test_when_it_is_due_next(example: dict[str, Any]) -> None:
    how, done, target = rule(example["rule"]), example["done"], example.get("target", {})
    assert how is not None
    due = how.next_date(
        date.fromisoformat(done["on"]),
        target=day(target.get("date")),
        anchor=day(example.get("anchor")),
    )
    number = how.next_mark(
        mark(done.get("odometer")),
        target=mark(target.get("odometer")),
        left_km=Decimal(example.get("left_km", "0")),
    )
    assert (due, number) == (day(example["next"]["date"]), mark(example["next"]["odometer"]))


def test_every_device_names_the_next_occurrence_alike() -> None:
    assert len(COMPLETED["ids"]) == 2
    for reminder, then in COMPLETED["ids"].items():
        assert str(following_id(UUID(reminder))) == then


@pytest.mark.parametrize("example", COMPLETED["cases"], ids=lambda example: example["name"])
def test_what_a_finished_occurrence_leaves(example: dict[str, Any]) -> None:
    how, done, target = rule(example["rule"]), example["done"], example["target"]
    assert how is not None
    rows = [row | {"id": str(index)} for index, row in enumerate(example["readings"])]
    with_it = None if done["reading"] is None else rows[done["reading"]]
    found = following(
        how,
        target=day(target.get("date")),
        mark=mark(target.get("odometer")),
        anchor=day(example["anchor"]),
        done_on=date.fromisoformat(done["on"]),
        done=mark(with_it and with_it | {"set_at": with_it["at"]}),
        reading_id=str(done["reading"]),
        distance=travelled(rows),
    )
    then, number = example["next"], found.mark and (found.mark.value, found.mark.unit)
    expected = then["odometer"] and (Decimal(then["odometer"]["value"]), then["odometer"]["unit"])
    assert (found.due_date, number) == (day(then["date"]), expected)
    assert found.anchor == day(then["anchor"])
    if found.mark and how.fixed and "odometer" in target:
        assert found.mark.at == datetime.fromisoformat(target["odometer"]["set_at"])


def test_a_long_gap_is_no_long_search() -> None:
    daily = Rule(every=1, period=Period.DAY, fixed=True)
    done = date(2026, 12, 29)
    assert daily.next_date(done, target=date(1, 1, 1)) == done + timedelta(days=1)


def test_the_age_of_a_reading_follows_the_owners_calendar() -> None:
    read = travelled([{"id": "a", "at": "2026-11-28T18:00:00Z", "value": "10", "unit": "km"}])
    number = Mark(Decimal(5000), ReadingUnit.KM, datetime(2026, 11, 1, tzinfo=UTC))
    jakarta = timezone(timedelta(hours=7))  # There it was the 29th already.
    ages = [
        measure_due(today=date(2026, 12, 29), distance=read, mark=number, zone=zone)
        for zone in (UTC, jakarta)
    ]
    assert [(age.reading_days, age.stale) for age in ages] == [(31, True), (30, False)]
    assert {age.status for age in ages} == {DueStatus.ON_TRACK}
