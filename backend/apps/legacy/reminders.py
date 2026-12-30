"""What a legacy reminder or plan becomes in Care, before anything is stored.

Nothing here counts as done or paid. LubeLogger moves a repeating reminder on and deletes a finished
one, so whatever the source still holds is open. See docs/adr/0048-import-reminders-as-open-work.md.
"""

from collections.abc import Iterable
from dataclasses import dataclass
from datetime import date
from decimal import Decimal
from enum import StrEnum
from typing import Any
from uuid import UUID, uuid5

from apps.care.recurrence import Period, Rule
from apps.records.models import MeterChange
from apps.records.serializers import LARGEST_READING

from .records import Adjustment, Entry, Note, check_notes, named, text_of
from .rules import DESCRIPTION_LIMIT, Destination
from .sources import Document

TABLES = ("reminderrecords", "planrecords")
_BY_DATE, _BY_ODOMETER, _WHICHEVER_FIRST = range(3)
_MONTHS, _DAYS = 1, 2
LONGEST_FORM = 999  # The most periods or days that the app lets people type.
_LONGEST = 32767  # And that it can store.


class State(StrEnum):
    NEW = "new"  # An import adds it.
    HERE = "here"  # Added before, whatever its owner has made of it since.
    REMOVED = "removed"  # Added before, and its owner deleted it.


@dataclass
class Work:
    """One reminder or plan as an import stores it, apart from the unit of its distances."""

    table: str
    id: int
    title: str
    notes: str
    due_date: date | None = None
    mileage: Decimal | None = None  # As the source stores it.
    shown: Decimal | None = None  # What the meter should show.
    # The last reading of a replaced meter, if the number means that one and not the present one.
    old_meter: Entry | None = None
    rule: Rule | None = None  # Without a unit.
    warn_days: int | None = None
    warn_distance: Decimal | None = None
    state: State = State.NEW

    @property
    def target(self) -> Destination:
        due = self.due_date or self.shown is not None or self.rule
        return Destination.REMINDER if due else Destination.PLANNED_WORK

    @property
    def measured(self) -> bool:
        """Whether it means nothing without a unit of distance."""
        repeats = self.rule is not None and self.rule.distance is not None
        return repeats or self.shown is not None or self.warn_distance is not None

    def client_id(self, vehicle: UUID) -> UUID:
        return uuid5(vehicle, f"{self.table}/{self.id}")


def convert_work(table: str, record: Document, *, hours: bool, note: Note) -> Work:
    title, notes = named(record, text_of(record.get("Notes")), DESCRIPTION_LIMIT, note)
    if not title:
        title = f"{'Reminder' if table == 'reminderrecords' else 'Plan'} {record['Id']}"
        note("no_name", "They have no description, so they are named after their number.")
    check_notes(notes, note)
    work = Work(table, record["Id"], title, notes)
    if table == "reminderrecords":
        _schedule(work, record, hours, note)
        if work.target is Destination.PLANNED_WORK:
            note("no_target", "Nothing says when they are due. They become planned work.")
    return work


def _schedule(work: Work, record: Document, hours: bool, note: Note) -> None:
    metric = _whole(record.get("Metric") or _BY_DATE)
    by_date = metric in (_BY_DATE, _WHICHEVER_FIRST)
    by_distance = metric in (_BY_ODOMETER, _WHICHEVER_FIRST)
    if not by_date and not by_distance:
        note("unsupported_rule", "What makes them due is unknown to the app. Look at the source.")
        return
    if by_distance and hours:
        by_distance = False
        note(
            "engine_hours",
            "They count engine hours, which no odometer shows. Only a date they name is kept.",
        )
    elif by_date != by_distance and (record.get("Mileage") if by_date else record.get("Date")):
        what = "reading" if by_date else "date"
        note("unused_target", f"LubeLogger ignores the {what} in their form, and so does this.")
    if by_date:
        work.due_date = record.get("Date")
        if work.due_date is None:
            note("no_date", "They name no date to be due on.")
    if by_distance:
        work.mileage = work.shown = _target(record, note)
    if record.get("IsRecurring") and (by_date or by_distance):
        work.rule = _rule(work, record, by_date, by_distance, note)
    if record.get("UseCustomThresholds"):
        _warn(work, record, by_date, by_distance, note)


def _target(record: Document, note: Note) -> Decimal | None:
    value = _whole(record.get("Mileage"))
    if 0 < value <= LARGEST_READING:
        return Decimal(value)
    if value == 0:
        note(
            "no_reading",
            "A reading of 0 names no distance. It stays empty. Repeating work gets the next one "
            "once it is logged with a reading.",
        )
    else:
        note("bad_reading", "They are due at a reading the app cannot store. It stays empty.")
    return None


def _rule(
    work: Work, record: Document, by_date: bool, by_distance: bool, note: Note
) -> Rule | None:
    """How it repeats, or None if the app has no such rule. Half of one would be another rule."""
    every: int | None = None
    period: Period | None = None
    distance: Decimal | None = None
    usable = True
    if by_date:
        every, period = _whole(record.get("ReminderMonthInterval")), Period.MONTH
        if not every:
            every = _whole(record.get("CustomMonthInterval"))
            unit = _whole(record.get("CustomMonthIntervalUnit", _MONTHS))
            usable = unit in (_MONTHS, _DAYS)
            period = Period.DAY if unit == _DAYS else Period.MONTH
        usable = usable and 0 < every <= _LONGEST
        if period is Period.MONTH and every % 12 == 0:  # The same days, in fewer words.
            every, period = every // 12, Period.YEAR
    if by_distance:
        distance = Decimal(
            _whole(record.get("ReminderMileageInterval"))
            or _whole(record.get("CustomMileageInterval"))
        )
        usable = usable and 0 < distance <= LARGEST_READING
    if not usable:
        note(
            "unsupported_rule",
            "How they repeat is incomplete or more than the app can store. They become something "
            "to do once, with the date and distance they have now.",
        )
        return None
    if distance is None and work.due_date is None:
        note("unsupported_rule", "They repeat by date, but no date says from when. They do not.")
        return None
    if every and every > LONGEST_FORM:
        note(
            "long_interval",
            f"They repeat after more than {LONGEST_FORM} periods. The app keeps that, but asks for "
            "a shorter interval before it saves a change.",
        )
    return Rule(every, period, distance, None, bool(record.get("FixedIntervals")))


def _warn(work: Work, record: Document, by_date: bool, by_distance: bool, note: Note) -> None:
    """LubeLogger has two levels. The app warns from the first one on."""
    levels = record.get("CustomThresholds")
    if not isinstance(levels, dict) or not levels:
        note("unsupported_warning", "The custom warning levels are missing or unreadable.")
        return

    def first(unit: str, most: int) -> int | None:
        values = [
            _whole(levels[key]) for key in (f"Urgent{unit}", f"VeryUrgent{unit}") if key in levels
        ]
        if values and min(values) >= 0 and max(values) <= most:
            return max(values)
        note("unsupported_warning", "The warning level is missing or invalid. The app chooses it.")
        return None

    if by_date and work.due_date:
        work.warn_days = first("Days", LONGEST_FORM)
    if by_distance and (work.shown is not None or work.rule):
        distance = first("Distance", int(LARGEST_READING))
        work.warn_distance = None if distance is None else Decimal(distance)


def _whole(value: Any) -> int:
    """LiteDB writes a number without a name as text. Whatever is no whole number counts as -1."""
    try:
        if isinstance(value, bool):
            return -1
        whole = int(value or 0)
        if isinstance(value, (float, Decimal)) and value != whole:
            return -1
        return whole
    except (TypeError, ValueError, OverflowError):
        return -1


def restore_targets(
    works: Iterable[Work], ordered: Iterable[Entry], adjustment: Adjustment | None, note: Any
) -> None:
    """Turn stored distances into what a meter should show, once restore_meter did so for readings.

    LubeLogger compares a reminder with stored readings, which go on across a replacement. The app
    compares it with the odometer that the vehicle had when the number was chosen.
    """
    difference = Decimal(adjustment.difference if adjustment else 0)
    read = [entry for entry in ordered if entry.shown is not None]
    changes = [n for n, entry in enumerate(read) if entry.change is MeterChange.REPLACEMENT]
    if read and not changes:
        return  # Nobody has read the new meter yet, so the stored distance still goes on.
    for work in works:
        if work.mileage is None or not difference:
            continue
        if work.mileage >= difference:
            work.shown = work.mileage - difference
            note(
                work,
                "new_meter_target",
                "LubeLogger added the old meter to the reading they are due at. It becomes what "
                "the new one will show.",
            )
        elif changes and changes[0] > 0:
            work.old_meter = read[changes[0] - 1]
            note(
                work,
                "old_meter_target",
                "They were due before the meter was replaced. They keep the reading of the old "
                "one, and the app counts how far that is past.",
            )
        else:
            work.shown = None
            if work.rule is None:
                work.warn_distance = None
            note(
                work,
                "lost_target",
                "They were due on a meter that nobody noted a reading of. The reading stays empty.",
            )
