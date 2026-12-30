"""What the details of a legacy vehicle become here, what changes on the way and what stays open.

The legacy application keeps purchase and sale days as text in whatever format its server used, and
0 for a year or price that nobody entered.
"""

import re
from collections.abc import Mapping
from dataclasses import dataclass, field
from datetime import date
from decimal import Decimal, InvalidOperation
from typing import Any

from apps.vehicles.models import LATEST_YEAR, OLDEST_YEAR, Powertrain, Vehicle

from .rules import VEHICLE_LIMITS
from .sources import Document

_DAY = re.compile(r"(\d{4}-\d{2}-\d{2})(?:[T ]00:00(?::00(?:\.0+)?)?)?")
_NAME_LIMIT: int = Vehicle._meta.get_field("name").max_length or 0
_CENTS = Decimal("0.001")  # The app stores three decimals of an amount
_TOO_MUCH = Decimal(10) ** 14  # and fourteen digits before them.
# Reasons that a final report sorts by.
NOT_ENTERED = "0 means that nobody entered it."
CHOSEN = "Chosen by the operator."


@dataclass(frozen=True)
class Conversion:
    """A value that is not carried over as it is. Without an after, the field stays empty."""

    field: str
    before: str | None  # None for an amount, which no report repeats.
    after: str | None
    reason: str


@dataclass
class Details:
    fields: dict[str, Any]
    archived: bool
    conversions: list[Conversion] = field(default_factory=list)
    unclear: list[str] = field(default_factory=list)  # Dates that need a decision.
    name: str = ""  # In full, even if the app stores less of it.

    @property
    def sold_too_early(self) -> bool:
        bought, sold = self.fields["purchased_at"], self.fields["sold_at"]
        return bool(bought and sold and sold < bought)


def day_of(value: Any) -> date | None:
    """The day that a text names beyond doubt, which only year, month and day in order do."""
    found = _DAY.fullmatch(str(value).strip())
    try:
        day = date.fromisoformat(found[1]) if found else None
    except ValueError:
        return None
    return day if day and OLDEST_YEAR <= day.year <= LATEST_YEAR else None


def convert(vehicle: Document, days: Mapping[str, date | None]) -> Details:
    """Days are the operator's decisions by legacy field, where None means unknown."""
    # The legacy application treats a vehicle as sold once this holds anything.
    result = Details({}, bool(_plain(vehicle, "SoldDate")))
    make, model = _plain(vehicle, "Make"), _plain(vehicle, "Model")
    result.name = f"{make} {model}".strip() or f"Vehicle {vehicle['Id']}"
    if not make and not model:
        result.conversions.append(
            Conversion("Model", "", result.name, "The source does not name it.")
        )
    electric = bool(vehicle.get("IsElectric"))
    result.fields = {
        # Make and model name it, and a name that is too long is their conversion already.
        "name": shorten(result.name, _NAME_LIMIT),
        "powertrain": Powertrain.BATTERY_ELECTRIC if electric else Powertrain.COMBUSTION,
        "make": _text(vehicle, "Make", result),
        "model": _text(vehicle, "Model", result),
        "license_plate": _text(vehicle, "LicensePlate", result),
        "year": _year(vehicle, result),
        "purchased_at": _day(vehicle, "PurchaseDate", days, result),
        "purchase_price": _price(vehicle, "PurchasePrice", result),
        "sold_at": _day(vehicle, "SoldDate", days, result),
        "sale_price": _price(vehicle, "SoldPrice", result),
    }
    if len(result.name) > _NAME_LIMIT and not any(
        c.field in ("Make", "Model") for c in result.conversions
    ):
        reason = f"The app shows a name of at most {_NAME_LIMIT} characters."
        result.conversions.append(Conversion("Model", result.name, result.fields["name"], reason))
    return result


def _plain(vehicle: Document, name: str) -> str:
    # PostgreSQL stores no NUL. A LiteDB source can hold one.
    return str(vehicle.get(name) or "").replace("\0", "").strip()


def shorten(text: str, most: int) -> str:
    return text if len(text) <= most else f"{text[: most - 1].rstrip()}…"


def _text(vehicle: Document, name: str, result: Details) -> str:
    text = _plain(vehicle, name)
    short = shorten(text, VEHICLE_LIMITS[name])
    if short != text:
        reason = f"The app stores at most {VEHICLE_LIMITS[name]} characters."
        result.conversions.append(Conversion(name, text, short, reason))
    return short


def _year(vehicle: Document, result: Details) -> int | None:
    raw = vehicle.get("Year") or 0
    try:
        year = int(str(raw))
    except ValueError:
        result.conversions.append(Conversion("Year", str(raw), None, "It is not a model year."))
        return None
    if OLDEST_YEAR <= year <= LATEST_YEAR:
        return year
    reason = "It is not a model year." if year else NOT_ENTERED
    result.conversions.append(Conversion("Year", str(year), None, reason))
    return None


def _day(
    vehicle: Document, name: str, days: Mapping[str, date | None], result: Details
) -> date | None:
    text = _plain(vehicle, name)
    if not text:
        return None
    day = day_of(text)
    if name in days:
        if days[name] != day:
            chosen = days[name]
            after = chosen.isoformat() if chosen else None
            result.conversions.append(Conversion(name, text, after, CHOSEN))
        return days[name]
    if day is None:
        result.unclear.append(name)
    return day


def _price(vehicle: Document, name: str, result: Details) -> Decimal | None:
    value = vehicle.get(name)
    if value is None:
        return None

    def leave_out(reason: str) -> None:
        result.conversions.append(Conversion(name, None, None, reason))

    try:
        price = Decimal(str(value))
    except InvalidOperation:
        price = Decimal("NaN")
    if price.is_finite() and price == 0:
        if name != "SoldPrice" or result.archived:  # No news about a vehicle that was not sold.
            leave_out(NOT_ENTERED)
        return None
    if not price.is_finite() or price < 0 or price >= _TOO_MUCH:
        leave_out("The app cannot store that amount.")
        return None
    rounded = price.quantize(_CENTS)
    if rounded >= _TOO_MUCH:
        leave_out("The app cannot store that amount.")
        return None
    if rounded != price:
        result.conversions.append(Conversion(name, None, "rounded", "The app stores 3 decimals."))
    return rounded
