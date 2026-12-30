"""Recorded spending by vehicle, category and period, from whole saved totals.

Mirrored by SpendReport in frontend/lib/features/statistics/domain/spend.dart. Both implementations
must agree with fixtures/calculations/export_selection.json.
"""

from collections.abc import Iterable, Mapping
from dataclasses import dataclass, field
from datetime import tzinfo
from decimal import Decimal
from uuid import UUID

from apps.records.models import Record
from apps.vehicles.models import Vehicle

from .distance import PeriodDistance
from .history import at_of, day_of
from .periods import DateSpan, buckets_for_span
from .spend import RecordedCosts, recorded_costs

_PAID = {"fuel", "charging", "maintenance", "expense"}


@dataclass
class Group:
    amount: Decimal = Decimal(0)
    records: int = 0

    def add(self, record: Record) -> None:
        self.amount += record.total_amount or 0
        self.records += 1


@dataclass
class CostReport:
    span: DateSpan | None
    costs: RecordedCosts
    payments: list[Record]
    # Something was paid in another currency and is left out.
    other_currency: bool
    vehicles: dict[UUID, Group] = field(default_factory=dict)
    # By record type, and for an expense also by its category.
    categories: dict[tuple[str, str], Group] = field(default_factory=dict)
    periods: dict[DateSpan, Group] = field(default_factory=dict)

    def covered_km(self, distance: PeriodDistance) -> Decimal | None:
        """The distance to divide by, or None while it does not cover the same time."""
        covered = (
            not self.other_currency
            and self.span is not None
            and (distance.start, distance.end) == (self.span.start, self.span.end)
            and all(vehicle.covers_window for vehicle in distance.vehicles)
        )
        return distance.distance_km if covered else None


def owned(record: Record, vehicle: Vehicle, zone: tzinfo) -> bool:
    """Whether a cost falls into the time its vehicle belonged to the garage."""
    day = day_of(record, zone)
    if vehicle.purchased_at and day < vehicle.purchased_at:
        return False
    if vehicle.sold_at:
        return day <= vehicle.sold_at
    return vehicle.archived_at is None or at_of(record) <= vehicle.archived_at


def within(record: Record, span: DateSpan | None, zone: tzinfo) -> bool:
    return span is None or span.start <= day_of(record, zone) <= span.end


def cost_report(
    records: Iterable[Record],
    vehicles: Mapping[UUID, Vehicle],
    currency: str,
    span: DateSpan | None,
    zone: tzinfo,
) -> CostReport:
    """[records] arrive newest first and stay in that order."""
    payments = []
    other_currency = False
    for record in records:
        vehicle = vehicles.get(record.vehicle_id)
        if vehicle is None or record.total_amount is None:
            continue
        if not within(record, span, zone) or not owned(record, vehicle, zone):
            continue
        if record.currency != currency:
            other_currency = True
        elif record.record_type in _PAID:
            payments.append(record)
    if span is None and payments:
        span = DateSpan(day_of(payments[-1], zone), day_of(payments[0], zone))
    report = CostReport(
        span,
        recorded_costs((record.record_type, record.total_amount) for record in payments),
        payments,
        other_currency,
    )
    buckets = buckets_for_span(span) if span and payments else []
    for record in payments:
        kind = (record.record_type, record.expense.category if hasattr(record, "expense") else "")
        report.vehicles.setdefault(record.vehicle_id, Group()).add(record)
        report.categories.setdefault(kind, Group()).add(record)
        while day_of(record, zone) < buckets[-1].start:
            buckets.pop()
        report.periods.setdefault(buckets[-1], Group()).add(record)
    return report
