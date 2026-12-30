"""Recorded costs from one saved total per record in a single currency and period."""

from collections.abc import Iterable
from decimal import Decimal
from typing import NamedTuple


class RecordedCosts(NamedTuple):
    energy: Decimal | None
    running: Decimal | None
    total: Decimal | None

    def per_km(self, km: Decimal | None, *, covered: bool) -> list[Decimal | None]:
        if not covered or km is None or km <= 0:
            return [None] * len(self)
        return [value / km if value is not None else None for value in self]


def recorded_costs(records: Iterable[tuple[str, Decimal | None]]) -> RecordedCosts:
    energy = running = total = None
    for kind, amount in records:
        if amount is None or kind not in {"fuel", "charging", "maintenance", "expense"}:
            continue
        total = (total or Decimal(0)) + amount
        if kind != "expense":
            running = (running or Decimal(0)) + amount
        if kind in {"fuel", "charging"}:
            energy = (energy or Decimal(0)) + amount
    return RecordedCosts(energy, running, total)
