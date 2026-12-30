"""Where work stands. Pure rules, without the database or the clock.

The client computes the same in frontend/lib/features/care/domain/due.dart. Both have to agree with
fixtures/calculations/reminder_due.json. Pausing, snoozing and archiving never change a status.
Whoever sends alerts leaves those out first.
"""

from dataclasses import dataclass
from datetime import UTC, date, tzinfo
from decimal import Decimal
from typing import TYPE_CHECKING

from django.db import models

from apps.records.distance import DistanceProblem, VehicleDistance
from apps.records.models import ReadingUnit, tenths

from .recurrence import Mark, Rule

if TYPE_CHECKING:
    from .models import Reminder

# Warnings for one-off work, and the most that a tenth of an interval can come to.
SOON_DAYS, SOON_KM = 7, Decimal(100)
MOST_SOON_DAYS, MOST_SOON_KM = 30, Decimal(500)
STALE_AFTER_DAYS = 30


class DueStatus(models.TextChoices):
    """The least urgent first."""

    PLANNED = "planned"
    ON_TRACK = "on_track"
    DUE_SOON = "due_soon"
    DUE = "due"
    OVERDUE = "overdue"


_URGENCY = list(DueStatus)


@dataclass(frozen=True)
class Due:
    status: DueStatus
    # Calendar days until the date, and kilometres until the number, to a tenth. Negative once
    # past. None without that threshold, or without a reading to measure from.
    days: int | None = None
    km: Decimal | None = None
    # Which of the two gives the status.
    date_counts: bool = False
    distance_counts: bool = False
    # Part of the distance is unknown, so that less than km may be left.
    at_most: bool = False
    # How old the reading behind km is, and whether that is too old to rely on. The date never
    # depends on it.
    reading_days: int | None = None
    stale: bool = False


def due_of(
    reminder: "Reminder",
    *,
    today: date,
    distance: VehicleDistance,
    zone: tzinfo = UTC,
    stale_after: int = STALE_AFTER_DAYS,
) -> Due:
    """How one reminder stands on [today], the owner's calendar day in [zone]."""
    warn_km = None
    if reminder.warn_value is not None:
        warn_km = ReadingUnit(reminder.warn_unit).to_km(reminder.warn_value)
    return measure_due(
        today=today,
        distance=distance,
        due_date=reminder.due_date,
        mark=reminder.mark,
        rule=reminder.schedule.rule if reminder.schedule else None,
        warn_days=reminder.warn_days,
        warn_km=warn_km,
        zone=zone,
        stale_after=stale_after,
    )


def measure_due(
    *,
    today: date,
    distance: VehicleDistance,
    due_date: date | None = None,
    mark: Mark | None = None,
    rule: Rule | None = None,
    warn_days: int | None = None,
    warn_km: Decimal | None = None,
    zone: tzinfo = UTC,
    stale_after: int = STALE_AFTER_DAYS,
) -> Due:
    """The most urgent of a date and a distance. The distance alone never raises an alarm without
    a reading, because nobody knows how far it is."""
    if due_date is None and mark is None and rule is None:
        return Due(DueStatus.PLANNED)
    days = None if due_date is None else (due_date - today).days
    km, at_most, reading_days = None, False, None
    if mark is not None:
        km, at_most, read_on = _left(mark, distance, zone)
        reading_days = None if read_on is None else (today - read_on).days
    by_date = by_distance = None
    if days is not None:
        by_date = _status(days, days <= (soon_days(rule) if warn_days is None else warn_days))
    if km is not None:
        by_distance = _status(km, km <= (soon_km(rule) if warn_km is None else warn_km))
    found = [one for one in (by_date, by_distance) if one is not None]
    status = max([DueStatus.ON_TRACK, *found], key=_URGENCY.index)
    return Due(
        status,
        days=days,
        km=km,
        date_counts=by_date == status,
        distance_counts=by_distance == status,
        at_most=at_most,
        reading_days=reading_days,
        stale=reading_days is not None and reading_days > stale_after,
    )


def soon_days(rule: Rule | None) -> int:
    """How many days ahead work is due soon unless its owner chose otherwise."""
    interval = rule.nominal_days if rule else None
    return SOON_DAYS if interval is None else min(MOST_SOON_DAYS, interval // 10)


def soon_km(rule: Rule | None) -> Decimal:
    interval = rule.distance_km if rule else None
    return SOON_KM if interval is None else min(MOST_SOON_KM, tenths(interval / 10))


def _status(left: int | Decimal, soon: bool) -> DueStatus:
    if left < 0:
        return DueStatus.OVERDUE
    if left == 0:
        return DueStatus.DUE
    return DueStatus.DUE_SOON if soon else DueStatus.ON_TRACK


def left_at(mark: Mark, distance: VehicleDistance, reading_id: str) -> Decimal | None:
    """How far the number still was at one reading. None when that reading is not counted."""
    now = next((row for row in distance.readings if row.reading.id == reading_id), None)
    if now is None or now.distance_km is None:
        return None
    counted = [
        (row.reading, row.distance_km) for row in distance.readings if row.distance_km is not None
    ]
    base, base_km = ([one for one in counted if one[0].at <= mark.at] or counted[:1])[-1]
    target = base_km + mark.unit.exact_km(mark.value) - base.km
    return tenths(target - now.distance_km)


def _left(
    mark: Mark, distance: VehicleDistance, zone: tzinfo
) -> tuple[Decimal | None, bool, date | None]:
    """The number belongs to the odometer the vehicle had at that moment. Measuring by vehicle
    distance from there keeps it right after a replacement or a rollover."""
    # A reading that is set aside has no distance.
    counted = [
        (row.reading, row.distance_km, row.problem)
        for row in distance.readings
        if row.distance_km is not None
    ]
    if not counted:
        return None, False, None
    before = [index for index, (reading, *_) in enumerate(counted) if reading.at <= mark.at]
    start = before[-1] if before else 0
    (base, base_km, _), (now, now_km, _) = counted[start], counted[-1]
    target = base_km + mark.unit.exact_km(mark.value) - base.km
    unknown = any(problem is not DistanceProblem.NONE for *_, problem in counted[start + 1 :])
    return tenths(target - now_km), unknown, now.at.astimezone(zone).date()
