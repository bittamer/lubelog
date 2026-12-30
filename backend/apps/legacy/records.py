"""What a legacy record becomes on the timeline, before anything is stored.

Every change on the way is noted through a callback, because a report has to name it. See
docs/adr/0046-import-records-with-their-files.md.
"""

import re
from collections import Counter
from collections.abc import Callable, Iterable, Iterator
from dataclasses import dataclass, field
from datetime import date
from decimal import Decimal, InvalidOperation
from itertools import groupby
from typing import Any
from uuid import UUID, uuid5

from rest_framework.exceptions import ValidationError

from apps.records.fuel import complete_purchase
from apps.records.models import (
    ChargingLocation,
    ExpenseCategory,
    MeterChange,
    RecordType,
    VisitCategory,
)
from apps.records.serializers import LARGEST_READING

from .details import shorten
from .rules import DESCRIPTION_LIMIT, EXPENSE_LABEL_LIMIT, TAG_LIMIT, Destination
from .sources import Document

NOTES_LIMIT = 5000  # What the app lets people type. A longer note is stored in full.
TYPES = {
    Destination.FUEL: RecordType.FUEL,
    Destination.CHARGING: RecordType.CHARGING,
    Destination.MAINTENANCE: RecordType.MAINTENANCE,
    Destination.EXPENSE: RecordType.EXPENSE,
    Destination.READING: RecordType.READING,
    Destination.NOTE: RecordType.NOTE,
}
_VISITS = {
    "servicerecords": VisitCategory.SERVICE,
    "collisionrecords": VisitCategory.REPAIR,
    "upgraderecords": VisitCategory.UPGRADE,
}
# Within a day. A reading comes first, because the app edits a meter change on a reading.
_ORDER = ("odometerrecords", "gasrecords", *_VISITS, "taxrecords", "notes")
_CATEGORIES = {str(label).casefold(): value for value, label in ExpenseCategory.choices}
_TOO_MUCH = Decimal(10) ** 14
_UNTOUCHED = (20, 80)  # The battery levels of a session whose owner never entered any.

Note = Callable[[str, str], None]


@dataclass(frozen=True)
class FileReference:
    """A file that a legacy record or vehicle names."""

    table: str
    record: int
    name: str
    location: str
    number: int = 0  # Tells apart several mentions of one location in one record.

    def client_id(self, vehicle: UUID) -> UUID:
        return uuid5(vehicle, f"{self.table}/{self.record}/{self.number}/{self.location}")


@dataclass
class Entry:
    """One record as an import stores it, apart from the units and the currency."""

    table: str
    id: int
    target: Destination
    day: date | None  # None for a note, which has none in the source.
    notes: str = ""
    description: str = ""
    total: Decimal | None = None
    mileage: Decimal | None = None  # As the source stores it.
    shown: Decimal | None = None  # What the meter showed.
    change: MeterChange = MeterChange.NONE
    end: Decimal | None = None
    detail: dict[str, Any] = field(default_factory=dict)
    items: list[tuple[str, Decimal | None]] = field(default_factory=list)
    files: list[FileReference] = field(default_factory=list)
    second: int = 0  # Its place within the day.

    def client_id(self, vehicle: UUID) -> UUID:
        """The same for every attempt, and another one if the vehicle was deleted in between."""
        return uuid5(vehicle, f"{self.table}/{self.id}")


@dataclass(frozen=True)
class Adjustment:
    """What the legacy application did to each reading typed after its owner turned this on."""

    difference: int
    multiplied: bool  # Then a stored reading does not tell what the meter showed.


def adjustment_of(vehicle: Document) -> Adjustment | None:
    if not vehicle.get("HasOdometerAdjustment"):
        return None
    try:
        difference = int(str(vehicle.get("OdometerDifference") or 0))
        multiplier = Decimal(str(vehicle.get("OdometerMultiplier") or 1))
    except (ValueError, InvalidOperation):
        return Adjustment(0, multiplied=True)
    found = Adjustment(difference, multiplied=multiplier != 1)
    return found if found.difference or found.multiplied else None


def text_of(value: Any) -> str:
    return str(value or "").replace("\0", "")  # PostgreSQL stores no NUL.


def files_of(table: str, record: Document) -> list[FileReference]:
    seen: Counter[str] = Counter()
    found = []
    for file in record.get("Files") or []:
        location = file.get("Location") or ""
        found.append(
            FileReference(table, record["Id"], file.get("Name") or "", location, seen[location])
        )
        seen[location] += 1
    return found


def convert_record(
    table: str, record: Document, target: Destination, *, hours: bool, note: Note
) -> Entry | None:
    """None if the timeline cannot hold it, which leaves it to the archive."""
    entry = Entry(table, record["Id"], target, record.get("Date"), files=files_of(table, record))
    if target is Destination.NOTE:
        note("no_date", "The source keeps no date for notes. They get the time of the import.")
    elif entry.day is None:
        note("no_date", "They have no date, so they have no place in a history. They are archived.")
        return None
    entry.notes = text_of(record.get("Notes"))
    entry.mileage = entry.shown = _mileage(record, target, hours, note)
    if target is Destination.READING and entry.mileage is None:
        return None
    entry.total = _total(record, target, note)
    if target is Destination.EXPENSE and entry.total is None:
        return None
    _DETAILS[target](entry, record, note)
    check_notes(entry.notes, note)
    return entry


def check_notes(notes: str, note: Note) -> None:
    if len(notes) > NOTES_LIMIT:
        note(
            "long_notes",
            f"Their notes are kept in full, but have to be under {NOTES_LIMIT} characters before "
            "the app saves a correction.",
        )


def _number(value: Any) -> Decimal:
    """Whatever is no number counts as one that is too high to store."""
    try:
        number = Decimal(str(value or 0))
    except InvalidOperation:
        return Decimal("Infinity")
    return number if number.is_finite() else Decimal("Infinity")


def _mileage(record: Document, target: Destination, hours: bool, note: Note) -> Decimal | None:
    if record.get("Mileage") is None:
        return None
    value = _number(record["Mileage"])
    standalone = target is Destination.READING
    lost = "They are archived." if standalone else "Their reading is left out."
    if value == 0 and not standalone:
        note("no_reading", "A reading of 0 means that nobody noted one. It stays empty.")
        return None
    if hours:
        note("engine_hours", f"They count engine hours, which no odometer shows. {lost}")
        return None
    if value < 0:
        note("below_zero", f"A value below zero cannot be stored. {lost}")
        return None
    if value > LARGEST_READING:
        note("too_much", f"A reading is higher than the app can store. {lost}")
        return None
    return value


def _total(record: Document, target: Destination, note: Note) -> Decimal | None:
    if "Cost" not in record:
        return None
    value = _number(record["Cost"])
    lost = "They are archived." if target is Destination.EXPENSE else "Their cost stays unknown."
    if value < 0:
        note("below_zero", f"A value below zero cannot be stored. {lost}")
        return None
    rounded = value.quantize(Decimal("0.001")) if value < _TOO_MUCH else _TOO_MUCH
    if rounded >= _TOO_MUCH:
        note("too_much", f"An amount is higher than the app can store. {lost}")
        return None
    if value == 0:
        if target is Destination.EXPENSE:
            note("no_cost", "A cost of 0 can mean free or unknown. A payment keeps the 0.")
            return rounded
        note("no_cost", "A cost of 0 can mean free or unknown. It becomes unknown.")
        return None
    if rounded != value:
        note("rounded", "An amount is rounded to 3 decimals.")
    return rounded


def _quantity(record: Document, places: int, limit: int, note: Note) -> Decimal | None:
    value = _number(record.get("Gallons"))
    if value == 0:
        note("no_quantity", "They have no quantity. It stays unknown.")
        return None
    if value < 0:
        note("below_zero", "A value below zero cannot be stored. Their quantity stays unknown.")
        return None
    rounded = value.quantize(Decimal(1).scaleb(-places)) if value < limit else Decimal(limit)
    if not 0 < rounded < limit:
        note("too_much", "A quantity is one the app cannot store. It stays unknown.")
        return None
    if rounded != value:
        note("rounded_quantity", f"A quantity is rounded to {places} decimals.")
    return rounded


def _fuel(entry: Entry, record: Document, note: Note) -> None:
    fuel: dict[str, Any] = {
        "volume": _quantity(record, 6, 10**8, note),
        "unit_price": None,
        "calculated": "none",
        "fill": "full" if record.get("IsFillToFull") else "partial",
        "missed": bool(record.get("MissedFuelUp")),
    }
    if fuel["volume"] is not None and entry.total is not None:
        try:
            # The price per unit follows from both, as it does for a fill-up typed in the app. Any
            # currency will do for that.
            complete_purchase({"fuel": fuel, "total_amount": entry.total, "currency": "-"})
        except ValidationError:
            fuel |= {"unit_price": None, "calculated": "none"}
    entry.detail = fuel


def _charging(entry: Entry, record: Document, note: Note) -> None:
    levels = record.get("StartingSoc"), record.get("EndingSoc")
    start, end = (
        level if isinstance(level, int) and 0 <= level <= 100 else None for level in levels
    )
    if levels == _UNTOUCHED:
        note("default_levels", "20 to 80 percent is what the form filled in. It stays empty.")
        start = end = None
    elif (start, end) != levels:
        note("too_much", "A battery level is not a percentage. It stays empty.")
    tagged = {tag.casefold() for tag in _tags(record)} & set(ChargingLocation.values)
    if len(tagged) != 1:
        note("no_location", "The source does not say where they charged. They count as Other.")
    entry.detail = {
        "energy_kwh": _quantity(record, 3, 10**6, note),
        "battery_start": start,
        "battery_end": end,
        "location": tagged.pop() if len(tagged) == 1 else ChargingLocation.OTHER.value,
    }


def _visit(entry: Entry, record: Document, note: Note) -> None:
    category = _VISITS[entry.table]
    entry.items = _items(entry.notes, entry.total)
    if entry.items:
        note(
            "itemized",
            "Their notes list prices that add up to the total. These became work items, and the "
            "total still counts once.",
        )
    _title(entry, record, DESCRIPTION_LIMIT, note)
    if not entry.description:
        entry.description = str(category.label)
        note("no_name", "They have no description, so they are named after their kind.")
    entry.detail = {"category": category.value, "tags": _short_tags(record, note)}


def _expense(entry: Entry, record: Document, note: Note) -> None:
    _title(entry, record, EXPENSE_LABEL_LIMIT, note)
    label, entry.description = entry.description, ""  # The app shows the label instead.
    category = _CATEGORIES.get(label.casefold())
    if category is None:
        note(
            "assumed_category",
            "They count as registration and tax, with their description as the label.",
        )
    entry.detail = {
        "category": category or ExpenseCategory.REGISTRATION_TAX.value,
        "label": "" if category else label,
    }


def _note_detail(entry: Entry, record: Document, note: Note) -> None:
    title = text_of(record.get("Description")).strip()
    text = text_of(record.get("NoteText"))
    entry.notes = "\n\n".join(part for part in (title, text) if part.strip())
    if not entry.notes:
        entry.notes = f"Note {entry.id}"
        note("no_name", "They are empty, so they are named after their number.")
    entry.detail = {"tags": _short_tags(record, note)}


def _reading(entry: Entry, record: Document, note: Note) -> None:
    pass  # The reading is all there is.


_DETAILS: dict[Destination, Callable[[Entry, Document, Note], None]] = {
    Destination.FUEL: _fuel,
    Destination.CHARGING: _charging,
    Destination.MAINTENANCE: _visit,
    Destination.EXPENSE: _expense,
    Destination.NOTE: _note_detail,
    Destination.READING: _reading,
}


def _title(entry: Entry, record: Document, limit: int, note: Note) -> None:
    entry.description, entry.notes = named(record, entry.notes, limit, note)


def named(record: Document, notes: str, limit: int, note: Note) -> tuple[str, str]:
    """Its description on one line, and its notes, which keep whatever that line has no room for."""
    full = " ".join(text_of(record.get("Description")).split())
    short = shorten(full, limit)
    if short != full:
        notes = f"{full}\n\n{notes}".strip()
        note("too_long", "A text is longer than the app stores. The notes keep all of it.")
    return short, notes


def _tags(record: Document) -> list[str]:
    return list(dict.fromkeys(t for tag in record.get("Tags") or [] if (t := text_of(tag).strip())))


def _short_tags(record: Document, note: Note) -> list[str]:
    tags = _tags(record)
    short = [shorten(tag, TAG_LIMIT) for tag in tags]
    if short != tags:
        note("too_long_tag", f"A tag is cut to {TAG_LIMIT} characters.")
    return short


# Work items

_LINE = re.compile(r"\s*[-*+•]\s+(?P<text>\S.*?)\s*")
_PRICED = re.compile(r"(?P<what>.*?\S)[\s:=]+(?P<amount>\d[\d.,]*)")


def _items(notes: str, total: Decimal | None) -> list[tuple[str, Decimal | None]]:
    """The priced lines of a list in the notes, if they add up to the total exactly.

    1.240 is one amount in Jakarta and another in London. The total settles which one it is, and
    whether the numbers are prices at all. Without that proof the notes alone keep them.
    """
    if total is None:
        return []
    lines = [found["text"] for line in notes.splitlines() if (found := _LINE.fullmatch(line))]
    for thousands, decimal in ((".", ","), (",", ".")):
        items: list[tuple[str, Decimal | None]] = []
        for line in lines:
            priced = _PRICED.fullmatch(line)
            amount = _amount(priced["amount"], thousands, decimal) if priced else None
            what = priced["what"] if priced and amount is not None else line
            items.append((shorten(what.rstrip(" :="), DESCRIPTION_LIMIT), amount))
        amounts = [amount for _, amount in items if amount is not None]
        if amounts and sum(amounts) == total:
            return items
    return []


def _amount(text: str, thousands: str, decimal: str) -> Decimal | None:
    t, d = re.escape(thousands), re.escape(decimal)
    if not re.fullmatch(rf"(?:\d{{1,3}}(?:{t}\d{{3}})+|\d+)(?:{d}\d{{1,3}})?", text):
        return None
    value = Decimal(text.replace(thousands, "").replace(decimal, "."))
    return value if value < _TOO_MUCH else None


# Order and meters


def arrange(entries: Iterable[Entry]) -> list[Entry]:
    """Oldest first. The source knows only days, so readings order what happened within one.

    A reading below the last one of an earlier day comes after those that are not, because the
    meter was replaced in between.
    """
    ordered: list[Entry] = []
    last: Decimal | None = None
    dated = sorted((e for e in entries if e.day), key=lambda e: e.day or date.min)
    for _, group in groupby(dated, key=lambda e: e.day):
        day = sorted(group, key=lambda e: _place(e, last))
        for second, entry in enumerate(day):
            entry.second = second
        ordered += day
        last = next((e.mileage for e in reversed(day) if e.mileage is not None), last)
    undated = sorted((e for e in entries if not e.day), key=lambda e: (_ORDER.index(e.table), e.id))
    for second, entry in enumerate(undated):
        entry.second = second
    return ordered + undated


def _place(entry: Entry, last: Decimal | None) -> tuple[bool, bool, Decimal, int, int]:
    value = entry.mileage
    fell = value is not None and last is not None and value < last
    return value is None, fell, value or Decimal(0), _ORDER.index(entry.table), entry.id


def restore_meter(
    ordered: list[Entry], adjustment: Adjustment | None, replaced: date, note: Callable[..., None]
) -> list[Entry]:
    """Turn readings since a replacement into what the new meter showed.

    Returns the entries that contradict the day, if any. Nothing should be stored then.
    """
    changed = False
    wrong: list[Entry] = []
    last: Decimal | None = None
    difference = Decimal(adjustment.difference if adjustment else 0)
    for entry in ordered:
        if entry.mileage is None or entry.day is None:
            continue
        if adjustment:
            new = changed or entry.mileage >= difference
        else:
            new = changed or last is None or entry.mileage < last
        if entry.day < replaced or (entry.day == replaced and not new):
            last = entry.mileage
            continue
        entry.shown = entry.mileage - difference
        if entry.shown < 0:
            wrong.append(entry)
            continue
        if not changed:
            changed = True
            entry.change = MeterChange.REPLACEMENT
            # The new meter began at 0 as far as the source knows, so the old one stopped here.
            if adjustment and difference >= max(last or 0, 0):
                entry.end = difference
                if entry.shown:
                    note(
                        entry,
                        "meter_gap",
                        "The new meter had already moved at its first reading. The app does not "
                        "count that distance.",
                    )
            else:
                note(
                    entry,
                    "meter_end",
                    "Nobody noted where the old meter stopped. The app marks the distance as a "
                    "minimum until its owner adds that.",
                )
    return wrong


def drops(ordered: Iterable[Entry]) -> Iterator[Entry]:
    """Readings below the one before, which nothing in the source explains."""
    last: Decimal | None = None
    for entry in ordered:
        if entry.shown is None:
            continue
        if last is not None and entry.shown < last and entry.change is MeterChange.NONE:
            yield entry
        last = entry.shown
