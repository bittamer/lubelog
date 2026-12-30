"""What becomes of each legacy record and field. The imports follow this table too.

A field that is not listed as kept counts as unsupported once it holds something, so a field from
another version of the legacy application is reported and never lost quietly.
"""

from collections.abc import Iterator
from dataclasses import dataclass
from enum import StrEnum
from typing import Any

from apps.care.models import Reminder
from apps.records.models import ExpenseDetail, Record
from apps.vehicles.models import Vehicle

from .sources import Document

DONE = 3  # A finished plan.


class Destination(StrEnum):
    """Where a legacy record ends up."""

    FUEL = "fuel"
    CHARGING = "charging"
    MAINTENANCE = "maintenance"
    EXPENSE = "expense"
    READING = "reading"
    NOTE = "note"
    REMINDER = "reminder"
    PLANNED_WORK = "planned_work"
    ARCHIVE = "archive"


class Outcome(StrEnum):
    """What happens to a field without a counterpart."""

    ARCHIVED = "archived"  # Kept in the portable legacy archive.
    LEFT_OUT = "left_out"  # A preference, or something the app works out itself.


_DESTINATIONS = {
    "servicerecords": Destination.MAINTENANCE,
    "collisionrecords": Destination.MAINTENANCE,
    "upgraderecords": Destination.MAINTENANCE,
    "taxrecords": Destination.EXPENSE,
    "odometerrecords": Destination.READING,
    "notes": Destination.NOTE,
    "reminderrecords": Destination.REMINDER,
}


def destination(table: str, record: Document, vehicle: Document | None) -> Destination:
    if vehicle is None:  # Shop supplies belong to none, and so does whatever outlived its vehicle.
        return Destination.ARCHIVE
    if table == "gasrecords":
        return Destination.CHARGING if vehicle.get("IsElectric") else Destination.FUEL
    if table == "planrecords" and record.get("Progress") != DONE:
        return Destination.PLANNED_WORK
    return _DESTINATIONS.get(table, Destination.ARCHIVE)


_WORK = {"Id", "VehicleId", "Date", "Mileage", "Description", "Cost", "Notes", "Files", "Tags"}
_ENERGY = {"Id", "VehicleId", "Date", "Mileage", "Gallons", "Cost", "Notes", "Files"}
_KEPT = {
    Destination.FUEL: _ENERGY | {"IsFillToFull", "MissedFuelUp"},
    Destination.CHARGING: _ENERGY | {"StartingSoc", "EndingSoc"},
    Destination.MAINTENANCE: _WORK,
    Destination.EXPENSE: {
        "Id", "VehicleId", "Date", "Description", "Cost", "Notes", "Files",
        # These say how IsRecurring repeats, which stands for all of them.
        "RecurringInterval", "CustomMonthInterval", "CustomMonthIntervalUnit",
    },
    # The distance is Mileage less InitialMileage.
    Destination.READING: {
        "Id", "VehicleId", "Date", "Mileage", "Notes", "Files", "DistanceTraveled",
    },
    Destination.NOTE: {"Id", "VehicleId", "Description", "NoteText", "Tags", "Files"},
    Destination.REMINDER: {
        "Id", "VehicleId", "Date", "Mileage", "Description", "Notes", "Metric", "IsRecurring",
        "FixedIntervals", "ReminderMileageInterval", "ReminderMonthInterval",
        "CustomMileageInterval", "CustomMonthInterval", "CustomMonthIntervalUnit",
        "CustomThresholds",  # UseCustomThresholds stands for them.
    },
    Destination.PLANNED_WORK: {
        "Id", "VehicleId", "Description", "Notes",
        "ReminderRecordId",  # Always the first of ReminderRecordIds.
    },
}  # fmt: skip
_KEPT_VEHICLE = {
    "Id", "Year", "Make", "Model", "LicensePlate", "PurchaseDate", "SoldDate", "PurchasePrice",
    "SoldPrice", "IsElectric", "ImageLocation",
    "OdometerMultiplier", "OdometerDifference",  # HasOdometerAdjustment stands for them.
}  # fmt: skip

# What a field holds when its owner never touched it, unless that is nothing, zero or false.
_DEFAULTS = {
    "IsFillToFull": True,
    "StartingSoc": 20,
    "EndingSoc": 80,
    "Priority": 1,
    "VehicleIdentifier": "LicensePlate",
    "DashboardMetrics": [0],
}


@dataclass(frozen=True)
class Unsupported:
    outcome: Outcome
    reason: str


_LEFT_OUT = {
    "InitialMileage": "The app compares each reading with the one before it.",
    "IsFillToFull": "The battery levels tell how full it was.",
    "DashboardMetrics": "A display preference.",
    "VehicleIdentifier": "A display preference.",
    "OdometerOptional": "A form preference. The app never requires a reading.",
}
_REASONS = {
    "UseCustomThresholds": "The app warns once, from the first level on. The second is not kept.",
    "Cost": "An estimate. Nothing has been paid, so it is not an expense.",
    "DateCreated": "Planned work has no date.",
    "DateModified": "Planned work has no date.",
    "EquipmentRecordId": "Equipment is not tracked.",
    "Files": "Files belong to records, and planned work has none yet.",
    "HasOdometerAdjustment": "Stored readings include it. --meter-replaced can take it out again.",
    "IsDiesel": "A powertrain is combustion, whatever the fuel.",
    "ImportMode": "The visit that completes planned work gets a category.",
    "IsRecurring": "The payment itself is imported. How it repeats is not.",
    "Priority": "Planned work has no order of its own.",
    "Progress": "Planned work is open until it is done.",
    "ReminderRecordIds": "Each is completed on its own. One visit can complete several.",
    "RequisitionHistory": "Stock is not tracked. Its cost is already part of the total.",
    "UseHours": "An odometer counts distance. These readings are engine hours.",
}


def unsupported(record: Document, target: Destination | None) -> Iterator[tuple[str, Unsupported]]:
    """The fields that hold something and have no counterpart. A target of None is a vehicle.

    A record that is archived whole keeps every field, so it has none.
    """
    if target is Destination.ARCHIVE:
        return
    kept = _KEPT_VEHICLE if target is None else _KEPT[target]
    for name, value in record.items():
        if name in kept or not _holds_something(name, value):
            continue
        if name == "ExtraFields":
            for custom in value:
                if isinstance(custom, dict) and custom.get("Value"):
                    reason = Unsupported(Outcome.ARCHIVED, "A custom field.")
                    yield f"ExtraFields: {custom.get('Name') or 'unnamed'}", reason
        elif name in _LEFT_OUT:
            yield name, Unsupported(Outcome.LEFT_OUT, _LEFT_OUT[name])
        else:
            reason_text = _REASONS.get(name, "Nothing in the app corresponds to it.")
            yield name, Unsupported(Outcome.ARCHIVED, reason_text)


def _holds_something(name: str, value: Any) -> bool:
    return value is not None and value != _DEFAULTS.get(name) and (bool(value) or name in _DEFAULTS)


def _limit(model: type[ExpenseDetail | Record | Reminder | Vehicle], name: str) -> int:
    longest: int = getattr(model._meta.get_field(name), "max_length")  # noqa: B009
    return longest


# The longest text the app stores, by legacy field.
VEHICLE_LIMITS = {
    "Make": _limit(Vehicle, "make"),
    "Model": _limit(Vehicle, "model"),
    "LicensePlate": _limit(Vehicle, "license_plate"),
}
DESCRIPTION_LIMIT = min(_limit(Record, "description"), _limit(Reminder, "title"))
EXPENSE_LABEL_LIMIT = _limit(ExpenseDetail, "label")
TAG_LIMIT = 100
