"""What LubeLogger's own reports say about a vehicle, by LubeLogger's rules and not by ours.

Follows VehicleLogic and GasHelper of the frozen application. The tests compare the results with
fixtures/legacy/*/lubelogger.json, which that application's own code calculated.
"""

from collections.abc import Iterable
from dataclasses import dataclass, field
from datetime import date
from decimal import Decimal, DivisionByZero, InvalidOperation

from .sources import Document, Source

# LubeLogger's own totals count these. Stock is left out, as its cost is already in a visit.
COSTED = ("gasrecords", "servicerecords", "collisionrecords", "upgraderecords", "taxrecords")
# And it looks for the highest and lowest reading in these.
READ_FROM = (
    "servicerecords", "collisionrecords", "gasrecords", "upgraderecords", "odometerrecords",
)  # fmt: skip

_PERCENT = Decimal(100)


@dataclass(frozen=True)
class Share:
    """What one fill-up or session adds to the average."""

    distance: int
    quantity: Decimal


@dataclass
class Average:
    """Distance by fuel or energy, over whatever LubeLogger counts for its average."""

    shares: dict[int, Share] = field(default_factory=dict)  # By number of the record.

    @property
    def distance(self) -> int:
        return sum(share.distance for share in self.shares.values())

    @property
    def quantity(self) -> Decimal:
        return sum((share.quantity for share in self.shares.values()), Decimal(0))

    @property
    def per_unit(self) -> Decimal | None:
        """None where LubeLogger shows 0, because it has nothing to divide."""
        if not self.distance or not self.quantity:
            return None
        return self.distance / self.quantity


@dataclass(frozen=True)
class Figures:
    total: Decimal
    highest: int  # 0 if there is no reading. LubeLogger cannot tell those apart.
    lowest: int
    average: Average


def figures(source: Source, vehicle: Document) -> Figures:
    number = vehicle["Id"]

    def own(table: str) -> list[Document]:
        return [r for r in source.documents[table] if r["VehicleId"] == number]

    costs = (Decimal(r.get("Cost") or 0) for table in COSTED for r in own(table))
    readings = [r.get("Mileage") or 0 for table in READ_FROM for r in own(table)]
    entered = [value for value in readings if value]
    return Figures(
        total=sum(costs, Decimal(0)),
        highest=max(readings, default=0),
        lowest=min(entered, default=0),
        average=average(own("gasrecords"), electric=bool(vehicle.get("IsElectric"))),
    )


def average(records: Iterable[Document], *, electric: bool) -> Average:
    ordered = sorted(
        records,
        key=lambda r: (r.get("Date") or date.min, r.get("Mileage") or 0, r.get("EndingSoc") or 0),
    )
    found = Average()
    last_reading = last_level = 0
    for index, record in enumerate(ordered):
        reading = record.get("Mileage") or 0
        quantity = Decimal(record.get("Gallons") or 0)
        distance = max(reading - last_reading, 0) if index else 0
        if electric and index:
            quantity = _used(record, quantity, last_level)
        full, missed = bool(record.get("IsFillToFull")), bool(record.get("MissedFuelUp"))
        # Only these get a figure of their own.
        measured = bool(index and reading and quantity > 0 and distance > 0) and not missed
        if (measured and (full or electric)) or (not missed and (not full or not reading)):
            found.shares[record["Id"]] = Share(distance, quantity)
        last_reading = reading or last_reading
        last_level = record.get("EndingSoc") or last_level
    return found


def _used(record: Document, charged: Decimal, last_level: int) -> Decimal:
    """What it takes for the energy used since the last session, from the battery levels alone."""
    start, end = (Decimal(record.get(n) or 0) / _PERCENT for n in ("StartingSoc", "EndingSoc"))
    try:
        capacity = charged / (end - start)
    except (DivisionByZero, InvalidOperation):
        return Decimal(0)
    return max((last_level / _PERCENT - start) * capacity, Decimal(0)) if last_level else Decimal(0)
