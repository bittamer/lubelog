"""One row for each record, with every value as its owner entered it."""

from collections.abc import Callable, Iterable, Mapping, Sequence
from datetime import tzinfo
from decimal import Decimal
from typing import NamedTuple
from uuid import UUID

from apps.notifications.models import MessageLanguage
from apps.records.models import Record

from .export_words import FILLS, TYPES, category_of, word
from .history import at_of, tags_of
from .spreadsheet import Cell, plain, write_csv


class _Context(NamedTuple):
    zone: tzinfo
    zone_name: str
    language: MessageLanguage

    def say(self, key: str) -> str:
        return word(key, self.language)

    def number(self, value: Decimal) -> str:
        text = plain(value)
        return text.replace(".", ",") if self.language is MessageLanguage.INDONESIAN else text


def _category(record: Record, context: _Context) -> str | None:
    for kind, name in (("maintenance", "category"), ("expense", "category")):
        if hasattr(record, kind):
            return category_of(kind, getattr(getattr(record, kind), name), context.language)
    if hasattr(record, "charging"):
        return category_of("charging", record.charging.location, context.language)
    return None


def _change(record: Record, context: _Context) -> str | None:
    if not hasattr(record, "reading") or record.reading.meter_change == "none":
        return None
    return context.say(record.reading.meter_change)


def _calculated(record: Record, context: _Context) -> str | None:
    names = {"total": "total", "volume": "volume_value", "unit_price": "unit_price_value"}
    key = names.get(record.fuel.calculated) if hasattr(record, "fuel") else None
    return context.say(key) if key else None


def _items(record: Record, context: _Context) -> str | None:
    if not hasattr(record, "maintenance"):
        return None
    return "\n".join(
        item.description
        if item.amount is None
        else f"{item.description}: {context.number(item.amount)} {record.currency}"
        for item in record.maintenance.items.all()
    )


def _related(record: Record) -> str | None:
    related = record.note.related if hasattr(record, "note") else None
    return str(related.client_id) if related and related.deleted_at is None else None


def _of(detail: str, name: str) -> Callable[[Record, _Context], Cell]:
    return lambda record, _: getattr(getattr(record, detail, None), name, None)


COLUMNS: Mapping[str, Callable[[Record, _Context], Cell]] = {
    "date": lambda r, c: at_of(r).astimezone(c.zone).date(),
    "time": lambda r, c: f"{at_of(r).astimezone(c.zone):%H:%M:%S}",
    "time_zone": lambda r, c: c.zone_name,
    "vehicle": lambda r, c: r.vehicle.name,
    "type": lambda r, c: TYPES[c.language][r.record_type],
    "category": _category,
    "description": lambda r, c: r.expense.label if hasattr(r, "expense") else r.description,
    "amount": lambda r, c: r.total_amount,
    "currency": lambda r, c: r.currency,
    "odometer": _of("reading", "entered_value"),
    "odometer_unit": _of("reading", "entered_unit"),
    "meter_change": _change,
    "meter_end": _of("reading", "meter_end_value"),
    "volume": _of("fuel", "volume"),
    "volume_unit": lambda r, c: c.say(r.fuel.unit) if hasattr(r, "fuel") else None,
    "unit_price": _of("fuel", "unit_price"),
    "calculated": _calculated,
    "grade": _of("fuel", "grade"),
    "station": _of("fuel", "station"),
    "fill": lambda r, c: FILLS[c.language][r.fuel.fill] if hasattr(r, "fuel") else None,
    "missed": lambda r, c: c.say("yes") if hasattr(r, "fuel") and r.fuel.missed else None,
    "energy": _of("charging", "energy_kwh"),
    "power": _of("charging", "power_kw"),
    "tariff": _of("charging", "tariff_per_kwh"),
    "battery_start": _of("charging", "battery_start"),
    "battery_end": _of("charging", "battery_end"),
    "minutes": _of("charging", "duration_minutes"),
    "current": lambda r, c: (r.charging.current or "").upper() if hasattr(r, "charging") else None,
    "workshop": _of("maintenance", "workshop"),
    "items": _items,
    "tags": lambda r, c: ", ".join(tags_of(r)),
    "notes": lambda r, c: r.notes,
    # Names only. The file itself still needs a signed-in member of the garage.
    "files": lambda r, c: "\n".join(file.name for file in r.attachments.all()),
    "record": lambda r, c: str(r.client_id),
    "related": lambda r, c: _related(r),
}


def record_csv(
    records: Iterable[Record],
    zone_name: str,
    zone: tzinfo,
    language: str,
    extra: Sequence[str] = (),
    extras: Mapping[UUID, Sequence[Cell]] | None = None,
) -> bytes:
    """Rows in the given order. [extras] holds the cells under [extra], by client ID."""
    context = _Context(zone, zone_name, MessageLanguage(language))
    rows = (
        [
            *(value(record, context) for value in COLUMNS.values()),
            *((extras or {}).get(record.client_id, [None] * len(extra))),
        ]
        for record in records
    )
    return write_csv([context.say(key) for key in (*COLUMNS, *extra)], rows, language)
