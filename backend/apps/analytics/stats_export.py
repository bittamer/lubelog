"""What a tab of Stats shows, as the records behind it or as the results drawn from them."""

from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from datetime import date, tzinfo
from decimal import Decimal
from fractions import Fraction
from typing import Any
from uuid import UUID

from django.db import models

from apps.garages.models import Garage
from apps.notifications.models import MessageLanguage
from apps.records.models import KM_PER_MILE, Record
from apps.vehicles.models import Vehicle

from .charging_usage import EnergyEntry, charging_usage
from .costs import CostReport, cost_report, owned, within
from .distance import PeriodDistance, _epoch_ms, garage_distance_analytics
from .export_words import TYPES, category_of, word
from .fuel_view import garage_fuel
from .history import at_of, day_of, entries
from .maintenance import maintenance_stats
from .periods import DateSpan, StatsPeriod
from .record_table import record_csv
from .spreadsheet import Cell, write_csv

LITRES_PER_GALLON = Decimal("3.785411784")
FIGURES = (
    "section",
    "vehicle",
    "group",
    "start",
    "end",
    "measure",
    "value",
    "unit",
    "count",
    "remark",
)


class StatsDataset(models.TextChoices):
    COSTS = "costs"
    ENERGY = "energy"
    DISTANCE = "distance"
    MAINTENANCE = "maintenance"


class _Figures:
    """Rows of one value each, in the owner's words."""

    def __init__(self, export: "StatsExport") -> None:
        self._say = export.say
        self.rows: list[list[Cell]] = []

    def add(
        self,
        section: str,
        measure: str,
        value: Cell,
        unit: str | None,
        span: DateSpan | None,
        *,
        vehicle: str | None = None,
        group: str | None = None,
        count: int | None = None,
        remark: str | None = None,
    ) -> None:
        dates = (span.start, span.end) if span else (None, None)
        named = (self._say(section), vehicle, group)
        self.rows.append([*named, *dates, self._say(measure), value, unit, count, remark])


@dataclass(frozen=True)
class StatsExport:
    """One selection in Stats, with the units its owner reads."""

    garage: Garage
    vehicles: Sequence[Vehicle]
    # The one vehicle that is chosen, or None for the garage.
    vehicle: Vehicle | None
    active_only: bool
    span: DateSpan | None
    today: date
    zone_name: str
    zone: tzinfo
    language: str
    distance_unit: str = "km"
    volume_unit: str = "litre"
    task: str = ""

    def records(self, dataset: str) -> bytes:
        match dataset:
            case StatsDataset.COSTS:
                return self._table(self._costs().payments)
            case StatsDataset.ENERGY:
                return self._table(self._energy())
            case StatsDataset.DISTANCE:
                return self._readings()
            case _:
                return self._visits()

    def results(self, dataset: str) -> bytes:
        figures = _Figures(self)
        match dataset:
            case StatsDataset.COSTS:
                self._cost_figures(figures)
            case StatsDataset.ENERGY:
                self._energy_figures(figures)
            case StatsDataset.DISTANCE:
                self._distance_figures(figures)
            case _:
                self._maintenance_figures(figures)
        header = [self.say(key) for key in FIGURES]
        return write_csv(header, figures.rows, self.language)

    def say(self, key: str) -> str:
        return word(key, self.language)

    def distance(self, km: Decimal | None) -> Fraction | None:
        if km is None:
            return None
        return Fraction(km) / Fraction(KM_PER_MILE) if self.distance_unit == "mi" else Fraction(km)

    def volume(self, litres: Decimal | None) -> Fraction | None:
        if litres is None:
            return None
        return Fraction(litres) / (
            Fraction(LITRES_PER_GALLON) if self.volume_unit == "gallon" else 1
        )

    # What each tab counts

    def _all(self) -> list[Record]:
        return list(entries(self.garage).filter(vehicle__in=self.vehicles))

    def _costs(self) -> CostReport:
        vehicles = {vehicle.pk: vehicle for vehicle in self.vehicles}
        return cost_report(self._all(), vehicles, self.garage.currency, self.span, self.zone)

    def _energy(self) -> list[Record]:
        vehicles = {vehicle.pk: vehicle for vehicle in self.vehicles}
        return [
            record
            for record in self._all()
            if (hasattr(record, "fuel") or hasattr(record, "charging"))
            and within(record, self.span, self.zone)
            and owned(record, vehicles[record.vehicle_id], self.zone)
        ]

    def _distance(self) -> PeriodDistance:
        return garage_distance_analytics(
            self.garage,
            preset=StatsPeriod.CUSTOM if self.span else StatsPeriod.ALL_TIME,
            today=self.today,
            custom_start=self.span.start if self.span else None,
            custom_end=self.span.end if self.span else None,
            vehicle=self.vehicle,
            active_only=self.active_only,
            time_zone=self.zone_name,
        )[1]

    def _maintenance(self) -> dict[str, Any]:
        return maintenance_stats(
            self.garage, list(self.vehicles), self.span, self.today, self.zone, self.task
        )

    # The records behind them

    def _table(
        self,
        records: Sequence[Record],
        extra: Sequence[str] = (),
        extras: Mapping[UUID, Sequence[Cell]] | None = None,
    ) -> bytes:
        return record_csv(records, self.zone_name, self.zone, self.language, extra, extras)

    def _readings(self) -> bytes:
        extras: dict[UUID, Sequence[Cell]] = {}
        for item in self._distance().readings:
            row = item.measured
            notes = [
                *([self.say("boundary")] if item.boundary else []),
                *([self.say(row.problem.value)] if row.problem.value != "none" else []),
            ]
            extras[UUID(row.reading.id)] = [
                self.distance(row.trip_km),
                self.distance(row.distance_km),
                self.distance_unit,
                "; ".join(notes),
            ]
        records = [record for record in self._all() if record.client_id in extras]
        columns = ("trip", "distance_then", "distance_unit", "reading_note")
        return self._table(records, columns, extras)

    def _visits(self) -> bytes:
        history = self._maintenance()["history"]
        extras: dict[UUID, Sequence[Cell]] = {
            visit["client_id"]: [
                visit["days"],
                self.distance(visit["distance_km"]),
                self.distance_unit if visit["distance_km"] is not None else None,
            ]
            for visit in history
        }
        records = [record for record in self._all() if record.client_id in extras]
        columns = ("interval_days", "interval_distance", "distance_unit")
        return self._table(records, columns, extras)

    # The results drawn from them

    def _cost_figures(self, figures: "_Figures") -> None:
        report = self._costs()
        currency = self.garage.currency
        distance = self._distance()
        km = report.covered_km(distance)
        remark = self.say("other_currency") if report.other_currency else None
        span = report.span
        for name, amount in zip(("energy", "running", "total"), report.costs, strict=True):
            if amount is None:
                continue
            count = len(report.payments) if name == "total" else None
            figures.add("total", f"{name}_cost", amount, currency, span, count=count, remark=remark)
            if km is not None and km > 0:
                rate = Fraction(amount) / (self.distance(km) or 1)
                unit = f"{currency}/{self.distance_unit}"
                note = self.say("estimated") if distance.estimated else None
                figures.add("total", f"{name}_rate", rate, unit, span, remark=note)
        if km is not None:
            figures.add("total", "distance", self.distance(km), self.distance_unit, span)
        names = {vehicle.pk: vehicle.name for vehicle in self.vehicles}
        for vehicle_id, group in report.vehicles.items():
            figures.add(
                "by_vehicle",
                "spending",
                group.amount,
                currency,
                span,
                vehicle=names[vehicle_id],
                count=group.records,
            )
        for (kind, category), group in report.categories.items():
            name = (
                category_of(kind, category, self.language)
                if category
                else TYPES[MessageLanguage(self.language)][kind]
            )
            figures.add(
                "by_category",
                "spending",
                group.amount,
                currency,
                span,
                group=name,
                count=group.records,
            )
        for bucket, group in report.periods.items():
            figures.add(
                "by_period", "spending", group.amount, currency, bucket, count=group.records
            )

    def _energy_figures(self, figures: "_Figures") -> None:
        records = self._energy()
        by_vehicle: dict[UUID, list[Record]] = {}
        for record in records:
            by_vehicle.setdefault(record.vehicle_id, []).append(record)
        vehicles = {str(vehicle.pk): vehicle for vehicle in self.vehicles}
        for distance in self._distance().vehicles:
            vehicle = vehicles[distance.vehicle_id]
            sources = by_vehicle.get(vehicle.pk)
            if not sources:
                continue
            usage = charging_usage([energy_entry(r) for r in sources], vehicle.powertrain, distance)
            currency = next((r.currency for r in sources if r.total_amount is not None), "")
            partial = self.say("partial") if usage.partial else None

            def add(
                measure: str,
                value: Decimal | Fraction | None,
                unit: str,
                *,
                name: str = vehicle.name,
                count: int | None = None,
                remark: str | None = None,
            ) -> None:
                if value is not None:
                    figures.add(
                        "by_vehicle",
                        measure,
                        value,
                        unit,
                        self.span,
                        vehicle=name,
                        count=count,
                        remark=remark,
                    )

            add("energy_cost", usage.cost, currency, count=len(sources), remark=partial)
            add("fuel_volume", self.volume(usage.litres), self._volume_name)
            add("fuel_cost", usage.fuel_cost, currency)
            add("charged", usage.kwh, "kWh")
            add("charging_cost", usage.charging_cost, currency)
            per_unit = Fraction(KM_PER_MILE) if self.distance_unit == "mi" else Fraction(1)
            if usage.cost_per_km is not None:
                unit = f"{currency}/{self.distance_unit}"
                add("energy_rate", usage.cost_per_km * per_unit, unit)
            if usage.km_per_kwh is not None:
                unit = f"{self.distance_unit}/kWh"
                add("charging_efficiency", usage.km_per_kwh / per_unit, unit)
        self._fuel_figures(figures, {record.client_id: record for record in self._all()})

    def _fuel_figures(self, figures: "_Figures", records: Mapping[UUID, Record]) -> None:
        economy_unit = f"{self.distance_unit}/{self._volume_name}"
        for vehicle, report in garage_fuel(self.garage, self.vehicles, self.span, self.zone):
            for interval in reversed(report.intervals):
                opening, closing = (
                    day_of(records[UUID(interval.client_ids[end])], self.zone) for end in (0, -1)
                )
                span = DateSpan(opening, closing)
                grade = self.say("mixed") if interval.grade is None else self._grade(interval.grade)
                km, volume = self.distance(interval.distance_km), self.volume(interval.litres)
                for measure, value, unit in (
                    ("distance", km, self.distance_unit),
                    ("fuel_volume", volume, self._volume_name),
                    ("fuel_economy", km / volume if km and volume else None, economy_unit),
                ):
                    figures.add(
                        "fuel_interval",
                        measure,
                        value,
                        unit,
                        span,
                        vehicle=vehicle.name,
                        group=grade,
                        count=len(interval.client_ids),
                    )
            for price in report.prices:
                volume = self.volume(price.litres)
                if volume:
                    figures.add(
                        "average_price",
                        "average_price",
                        Fraction(price.amount) / volume,
                        f"{price.currency}/{self._volume_name}",
                        self.span,
                        vehicle=vehicle.name,
                        group=self._grade(price.grade),
                        count=len(price.client_ids),
                    )

    @property
    def _volume_name(self) -> str:
        return self.say(self.volume_unit)

    def _grade(self, name: str) -> str:
        return name or self.say("unnamed")

    def _distance_figures(self, figures: "_Figures") -> None:
        report = self._distance()

        def remark(*, estimated: bool, minimum: bool) -> str | None:
            said = [
                *([self.say("estimated")] if estimated else []),
                *([self.say("minimum")] if minimum else []),
            ]
            return "; ".join(said) or None

        def covered(start: date | None, end: date | None) -> DateSpan | None:
            return DateSpan(start, end) if start and end else None

        if report.distance_km is not None:
            figures.add(
                "total",
                "distance",
                self.distance(report.distance_km),
                self.distance_unit,
                covered(report.covered_start, report.covered_end),
                remark=remark(estimated=report.estimated, minimum=report.minimum),
            )
        for vehicle in report.vehicles:
            if vehicle.distance_km is not None:
                figures.add(
                    "by_vehicle",
                    "distance",
                    self.distance(vehicle.distance_km),
                    self.distance_unit,
                    covered(vehicle.covered_start, vehicle.covered_end),
                    vehicle=vehicle.name,
                    remark=remark(estimated=vehicle.estimated, minimum=vehicle.minimum),
                )
        for bucket in reversed(report.buckets):
            # A period nobody measured stays out instead of reading as zero.
            if bucket.distance_km is not None:
                figures.add(
                    "by_period",
                    "distance",
                    self.distance(bucket.distance_km),
                    self.distance_unit,
                    DateSpan(bucket.start, bucket.end),
                    remark=remark(estimated=bucket.estimated, minimum=bucket.minimum),
                )

    def _maintenance_figures(self, figures: "_Figures") -> None:
        report = self._maintenance()
        if not report["visits"]:
            return
        currency, group = self.garage.currency, self.task.strip() or None

        def summary(
            section: str, row: dict[str, Any], span: DateSpan | None, vehicle: str | None = None
        ) -> None:
            for measure, value, unit in (
                ("visits", row["visits"], None),
                ("unknown_totals", row["unknown"] or None, None),
                ("spending", row["total"], currency),
            ):
                if value is not None:
                    figures.add(section, measure, value, unit, span, vehicle=vehicle, group=group)

        summary("total", report, self.span)
        names = {vehicle.pk: vehicle.name for vehicle in self.vehicles}
        dates = {visit["client_id"]: visit["occurred_at"] for visit in report["history"]}
        for row in report["vehicles"]:
            name = names[row["vehicle_id"]]
            summary("by_vehicle", row, self.span, name)
            last = dates[row["latest"]].astimezone(self.zone).date()
            for measure, value, unit, until in (
                ("since_days", row["since_days"], self.say("days"), row["as_of"]),
                (
                    "since_distance",
                    self.distance(row["since_km"]),
                    self.distance_unit,
                    row["through"],
                ),
            ):
                if value is not None:
                    span = DateSpan(last, until)
                    figures.add("by_vehicle", measure, value, unit, span, vehicle=name, group=group)
        for bucket in reversed(report["buckets"]):
            if bucket["visits"]:
                summary("by_period", bucket, DateSpan(bucket["start"], bucket["end"]))


def energy_entry(record: Record) -> EnergyEntry:
    quantity = record.charging.energy_kwh if hasattr(record, "charging") else record.fuel.volume
    if hasattr(record, "fuel") and quantity is not None and record.fuel.unit == "gallon":
        quantity *= LITRES_PER_GALLON
    return EnergyEntry(
        at_ms=_epoch_ms(at_of(record)),
        charging=hasattr(record, "charging"),
        quantity=quantity,
        cost=record.total_amount,
        currency=record.currency,
        missed=hasattr(record, "fuel") and record.fuel.missed,
    )
