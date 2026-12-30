"""Vehicle distance across meter changes. See docs/adr/0019-vehicle-distance.md.

The client computes the same in frontend/lib/features/history/domain/vehicle_distance.dart. Both
have to agree with fixtures/calculations/vehicle_distance.json.
"""

from collections.abc import Collection, Iterable
from dataclasses import dataclass
from datetime import datetime
from decimal import Decimal
from uuid import UUID

from django.db import models

from apps.vehicles.models import Vehicle

from .models import MeterChange, ReadingDetail, ReadingUnit, tenths

ZERO = Decimal(0)


class DistanceProblem(models.TextChoices):
    NONE = "none"
    # It contradicts the readings around it, so it is not counted.
    OUT_OF_LINE = "out_of_line"
    # The odometer fell and nothing says why. The distance since the last reading is unknown.
    UNEXPLAINED_DROP = "unexplained_drop"
    # The odometer was replaced and nobody noted where the old one stopped.
    END_UNKNOWN = "end_unknown"


@dataclass(frozen=True)
class Observation:
    """An odometer reading in exact kilometres. Rounding waits until the result is shown."""

    id: str
    at: datetime
    km: Decimal
    change: MeterChange = MeterChange.NONE
    end_km: Decimal | None = None

    @classmethod
    def entered(
        cls, id: str, at: datetime, value: Decimal, unit: str, change: str, end: Decimal | None
    ) -> "Observation":
        exact = ReadingUnit(unit).exact_km
        return cls(id, at, exact(value), MeterChange(change), None if end is None else exact(end))

    @property
    def arrival(self) -> Decimal | None:
        """Where the odometer before any change would stand now. Null when nobody knows."""
        if self.change is MeterChange.ROLLOVER and self.end_km is not None:
            return self.end_km + self.km
        return self.end_km if self.change is MeterChange.REPLACEMENT else self.km

    def follows(self, km: Decimal) -> bool:
        """Whether the odometer can have come here from [km] without going back.

        Compared to a tenth, because 160.9 km after 100 mi is the same place and not a step back.
        """
        limit = self.end_km if self.change is MeterChange.ROLLOVER else self.arrival
        return limit is not None and tenths(km) <= tenths(limit)


@dataclass(frozen=True)
class MeasuredReading:
    reading: Observation
    # Since the last counted reading. Null when there is none, or when nobody knows.
    trip_km: Decimal | None
    # The vehicle's total so far. Null when the reading is not counted.
    distance_km: Decimal | None
    problem: DistanceProblem = DistanceProblem.NONE


@dataclass(frozen=True)
class VehicleDistance:
    """Every reading oldest first. The last one is what the odometer shows now."""

    readings: list[MeasuredReading]

    @property
    def distance_km(self) -> Decimal | None:
        return self.readings[-1].distance_km if self.readings else None

    @property
    def complete(self) -> bool:
        """Otherwise the distance is a minimum."""
        return all(reading.problem is DistanceProblem.NONE for reading in self.readings)


@dataclass(frozen=True)
class _Point:
    """A counted reading. Without an index, the odometer as it left the factory."""

    index: int | None
    km: Decimal
    total: Decimal


def measure(observations: Iterable[Observation]) -> VehicleDistance:
    """Add up trips between readings that agree. Never guesses a trip, and never a negative one.

    Where one reading alone contradicts its neighbours, it is set aside. Any other drop leaves an
    unknown distance. Both keep the total at or below what the vehicle really covered.
    """
    ordered = sorted(
        observations, key=lambda one: (one.at, one.change is not MeterChange.NONE, one.km, one.id)
    )
    measured: list[MeasuredReading] = []
    last = _Point(None, ZERO, ZERO)
    # The counted reading before it, unless the odometer changed or broke off in between.
    before: _Point | None = None
    for index, reading in enumerate(ordered):
        following = ordered[index + 1] if index + 1 < len(ordered) else None
        changed = reading.change is not MeterChange.NONE
        problem, since = DistanceProblem.NONE, None
        if reading.arrival is None:
            problem = DistanceProblem.END_UNKNOWN
        elif reading.follows(last.km):
            since = last
        elif not changed and following is not None and following.follows(last.km):
            measured.append(MeasuredReading(reading, None, None, DistanceProblem.OUT_OF_LINE))
            continue
        elif before is not None and last.index is not None and reading.follows(before.km):
            measured[last.index] = MeasuredReading(
                ordered[last.index], None, None, DistanceProblem.OUT_OF_LINE
            )
            since = before
        else:
            problem = DistanceProblem.UNEXPLAINED_DROP
        trip, total = None, last.total
        if since is not None and reading.arrival is not None:
            covered = max(ZERO, reading.arrival - since.km)
            total = since.total + covered
            trip = None if since.index is None else covered
        measured.append(MeasuredReading(reading, trip, total, problem))
        before = None if changed else since
        last = _Point(index, reading.km, total)
    return VehicleDistance(measured)


def vehicle_distance(vehicle: Vehicle, only: Collection[UUID] | None = None) -> VehicleDistance:
    """With client IDs, as if the vehicle had no other records."""
    details = ReadingDetail.objects.filter(
        record__vehicle=vehicle, record__deleted_at=None
    ).select_related("record")
    if only is not None:
        details = details.filter(record__client_id__in=only)
    return measure(
        Observation.entered(
            # The device that saved it knows this id too, so both sides break ties alike.
            id=str(detail.record.client_id),
            at=_milliseconds(detail.record.occurred_at),
            value=detail.entered_value,
            unit=detail.entered_unit,
            change=detail.meter_change,
            end=detail.meter_end_value,
        )
        for detail in details
    )


def _milliseconds(at: datetime) -> datetime:
    """All that devices keep. Anything finer would order readings differently there."""
    return at.replace(microsecond=at.microsecond // 1000 * 1000)
