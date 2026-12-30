"""Full-tank intervals and volume-weighted pump prices for one vehicle."""

from collections.abc import Iterable
from dataclasses import dataclass, field, replace
from datetime import datetime
from decimal import Decimal, localcontext

from apps.records.distance import Observation, measure


@dataclass(frozen=True)
class Fill:
    id: str
    at: datetime
    volume: Decimal | None
    unit: str
    grade: str
    fill: str
    missed: bool
    price: Decimal | None
    currency: str
    calculated_price_total: Decimal | None = None

    @property
    def litres(self) -> Decimal | None:
        if self.volume is None:
            return None
        return self.volume * Decimal("3.785411784") if self.unit == "gallon" else self.volume


@dataclass
class Interval:
    grade: str | None
    distance_km: Decimal
    litres: Decimal
    client_ids: list[str]


@dataclass
class Price:
    grade: str
    currency: str
    amount: Decimal = Decimal(0)
    litres: Decimal = Decimal(0)
    client_ids: list[str] = field(default_factory=list)


@dataclass
class FuelReport:
    distance_km: Decimal | None
    litres: Decimal | None
    intervals: list[Interval]
    prices: list[Price]


def fuel_report(
    fills: Iterable[Fill],
    readings: Iterable[Observation],
    *,
    start: datetime | None = None,
    end: datetime | None = None,
    economy: bool = True,
) -> FuelReport:
    """Use the closing date for whole intervals, the purchase date for prices."""
    points = {}
    segment = 0
    for row in measure(readings).readings:
        if row.distance_km is None:
            continue
        if row.trip_km is None:
            segment += 1
        points[row.reading.id] = (segment, row.distance_km)
    intervals = []
    prices: dict[tuple[str, str], Price] = {}
    names: dict[str, str] = {}
    chain: list[Fill] = []
    for fill in sorted(fills, key=lambda f: (f.at, f.id)):
        if end is not None and fill.at >= end:
            break
        name = fill.grade.strip()
        fill = replace(fill, grade=names.setdefault(name.lower(), name))
        included = start is None or fill.at >= start
        if (
            included
            and fill.price is not None
            and fill.volume is not None
            and fill.litres is not None
        ):
            price = prices.setdefault((fill.grade, fill.currency), Price(fill.grade, fill.currency))
            with localcontext(prec=50):
                price.amount += (
                    fill.calculated_price_total
                    if fill.calculated_price_total is not None
                    else fill.price * fill.volume
                )
            price.litres += fill.litres
            price.client_ids.append(fill.id)
        if not economy:
            continue
        if fill.missed or fill.volume is None:
            chain = []
        if chain:
            chain.append(fill)
        if fill.fill != "full":
            continue
        point = points.get(fill.id)
        if included and chain and point is not None:
            previous = points[chain[0].id]
            km = point[1] - previous[1]
            if point[0] == previous[0] and km > 0:
                grades = {item.grade for item in chain[1:]}
                litres = sum((item.litres or Decimal(0) for item in chain[1:]), Decimal(0))
                intervals.append(
                    Interval(
                        grades.pop() if len(grades) == 1 else None,
                        km,
                        litres,
                        [item.id for item in chain],
                    )
                )
        chain = [fill] if point is not None else []
    return FuelReport(
        sum((i.distance_km for i in intervals), Decimal(0)) if intervals else None,
        sum((i.litres for i in intervals), Decimal(0)) if intervals else None,
        intervals,
        list(prices.values()),
    )
