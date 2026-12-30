"""When repeating work is due next. Pure rules, without the database or the clock.

The client computes the same in frontend/lib/features/care/domain/recurrence.dart. Both have to
agree with fixtures/calculations/schedule_next.json. See docs/adr/0037-maintenance-schedules.md.
"""

from calendar import monthrange
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from decimal import ROUND_FLOOR, Decimal

from django.db import models

from apps.records.models import KM_PER_MILE, ReadingUnit, tenths


class Period(models.TextChoices):
    DAY = "day"
    WEEK = "week"
    MONTH = "month"
    YEAR = "year"


# How long each one counts when a warning is a share of it. The due date itself uses the calendar.
_DAYS = {Period.DAY: 1, Period.WEEK: 7, Period.MONTH: 30, Period.YEAR: 365}


@dataclass(frozen=True)
class Mark:
    """A number on an odometer. The moment tells which odometer it means after a replacement."""

    value: Decimal
    unit: ReadingUnit
    at: datetime


@dataclass(frozen=True)
class Rule:
    """How often work repeats: by time, by distance or by whichever comes first.

    Fixed targets stay on their own grid. Any other counts from when the work was really done.
    """

    every: int | None = None
    period: Period | None = None
    distance: Decimal | None = None
    unit: ReadingUnit | None = None
    fixed: bool = False

    def next_date(
        self, done_on: date, *, target: date | None = None, anchor: date | None = None
    ) -> date | None:
        """The date after work done on [done_on], or None when time does not count.

        A fixed rule goes on from [target], the date it was due, and skips dates that have passed
        as well. Counting from [anchor], where the grid began, keeps the 31st after a short month.
        """
        if self.every is None or self.period is None:
            return None
        start, after = done_on, done_on
        if self.fixed:
            start = anchor or target or done_on
            after = max(done_on, target or done_on)
        steps = max(1, _whole_steps(start, after, self.every, self.period))
        while (due := _later(start, self.every * steps, self.period)) <= after:
            steps += 1
        return due

    def next_mark(
        self, done: Mark | None, *, target: Mark | None = None, left_km: Decimal = Decimal(0)
    ) -> Mark | None:
        """The number after work done at [done], or None when distance does not count.

        None as well without a reading. Then the distance waits, and no older reading stands in.
        A fixed rule goes on from [target], the number it was due at. [left_km] is how far that
        still was, negative once past, measured in vehicle distance as Due does.
        """
        if self.distance is None or self.unit is None or done is None:
            return None
        start, steps = done, 1
        if self.fixed and target is not None:
            passed = (-left_km / self.unit.exact_km(self.distance)).to_integral_value(ROUND_FLOOR)
            start, steps = target, max(0, int(passed)) + 1
        added = self.distance * steps
        if start.unit != self.unit:
            to_miles = start.unit == ReadingUnit.MI
            added = added / KM_PER_MILE if to_miles else added * KM_PER_MILE
        return Mark(tenths(start.value + added), start.unit, start.at)

    @property
    def nominal_days(self) -> int | None:
        if self.every is None or self.period is None:
            return None
        return self.every * _DAYS[self.period]

    @property
    def distance_km(self) -> Decimal | None:
        """The exact distance between two targets in kilometres."""
        if self.distance is None or self.unit is None:
            return None
        return self.unit.exact_km(self.distance)


def _whole_steps(start: date, after: date, count: int, period: Period) -> int:
    """Never more than it takes to pass [after], so that a long gap needs no long search."""
    if period in (Period.DAY, Period.WEEK):
        return (after - start).days // (count * _DAYS[period])
    months = (after.year - start.year) * 12 + after.month - start.month
    return months // (count * (12 if period is Period.YEAR else 1))


def _later(start: date, count: int, period: Period) -> date:
    """The same day [count] periods on, or the last one of a month too short for it."""
    if period in (Period.DAY, Period.WEEK):
        return start + timedelta(days=count * _DAYS[period])
    months = start.year * 12 + start.month - 1 + count * (12 if period is Period.YEAR else 1)
    year, month = months // 12, months % 12 + 1
    return date(year, month, min(start.day, monthrange(year, month)[1]))
