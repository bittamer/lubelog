"""Recorded inputs for one vehicle, already scoped to the period and ownership."""

from collections.abc import Iterable, Sequence
from dataclasses import dataclass
from decimal import Decimal
from fractions import Fraction

from .distance import VehiclePeriodDistance


@dataclass(frozen=True)
class EnergyEntry:
    at_ms: int
    charging: bool
    quantity: Decimal | None  # kWh for charging, litres for fuel
    cost: Decimal | None
    currency: str
    missed: bool = False


@dataclass(frozen=True)
class ChargingUsage:
    litres: Decimal | None
    kwh: Decimal | None
    fuel_cost: Decimal | None
    charging_cost: Decimal | None
    cost: Decimal | None
    cost_per_km: Fraction | None
    km_per_kwh: Fraction | None
    partial: bool


def _known(values: Iterable[Decimal | None]) -> Decimal | None:
    amounts = [v for v in values if v is not None]
    return sum(amounts, Decimal(0)) if amounts else None


def charging_usage(
    entries: Sequence[EnergyEntry],
    powertrain: str,
    distance: VehiclePeriodDistance,
    *,
    incomplete: bool = False,
) -> ChargingUsage:
    charges = [e for e in entries if e.charging]
    fills = [e for e in entries if not e.charging]
    kwh = _known(e.quantity for e in charges)
    currencies = {e.currency for e in entries if e.cost is not None}
    cost = _known(e.cost for e in entries) if len(currencies) == 1 else None
    km = distance.distance_km
    start, end = distance.covered_start_ms, distance.covered_end_ms
    covered = (
        not incomplete
        and not distance.has_discontinuity
        and start is not None
        and end is not None
        and all(start <= e.at_ms <= end and not e.missed for e in entries)
    )
    denominator = Fraction(km) if covered and km and km > 0 else None
    priced = cost is not None and all(e.cost is not None for e in entries)
    measured = all(e.quantity is not None for e in entries)
    missing_source = powertrain == "plug_in_hybrid" and (not charges or not fills)
    return ChargingUsage(
        litres=_known(e.quantity for e in fills),
        kwh=kwh,
        fuel_cost=_known(e.cost for e in fills) if cost is not None else None,
        charging_cost=_known(e.cost for e in charges) if cost is not None else None,
        cost=cost,
        cost_per_km=Fraction(cost) / denominator
        if priced and cost is not None and denominator
        else None,
        km_per_kwh=denominator / Fraction(kwh)
        if denominator
        and powertrain == "battery_electric"
        and not fills
        and measured
        and kwh
        and kwh > 0
        else None,
        partial=not denominator or not priced or not measured or missing_source,
    )
