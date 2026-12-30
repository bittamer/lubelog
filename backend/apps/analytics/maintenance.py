"""Task histories over whole invoices. See docs/analytics.md."""

from collections import defaultdict
from datetime import date, tzinfo
from decimal import Decimal
from typing import Any
from uuid import UUID

from django.db.models import Q

from apps.garages.models import Garage
from apps.records.distance import Observation, measure
from apps.records.models import Record
from apps.vehicles.models import Vehicle

from .periods import DateSpan, buckets_for_span, choose_granularity


def _summary(rows: list[Record]) -> dict[str, Any]:
    amounts = [r.total_amount for r in rows if r.total_amount is not None]
    return {
        "visits": len(rows),
        "unknown": len(rows) - len(amounts),
        "total": sum(amounts, Decimal(0)) if amounts else None,
    }


def _positions(rows: list[Record], zone: tzinfo) -> dict[str, tuple[int, Decimal, date]]:
    observations = []
    dates = {}
    for row in rows:
        if not hasattr(row, "reading"):
            continue
        detail = row.reading
        key = str(row.client_id)
        dates[key] = row.occurred_at.astimezone(zone).date()
        observations.append(
            Observation.entered(
                key,
                row.occurred_at.replace(microsecond=row.occurred_at.microsecond // 1000 * 1000),
                detail.entered_value,
                detail.entered_unit,
                detail.meter_change,
                detail.meter_end_value,
            )
        )
    segment = 0
    positions = {}
    for point in measure(observations).readings:
        if point.distance_km is None:
            continue
        if point.trip_km is None:
            segment += 1
        key = point.reading.id
        positions[key] = (segment, point.distance_km, dates[key])
    return positions


def _distance(positions: dict[str, tuple[int, Decimal, date]], a: str, b: str) -> Decimal | None:
    if a not in positions or b not in positions or positions[a][0] != positions[b][0]:
        return None
    delta = positions[b][1] - positions[a][1]
    return delta if delta >= 0 else None


def maintenance_stats(
    garage: Garage,
    vehicles: list[Vehicle],
    span: DateSpan | None,
    today: date,
    zone: tzinfo,
    task: str,
) -> dict[str, Any]:
    def local_day(record: Record) -> date:
        return record.occurred_at.astimezone(zone).date()

    scoped = {v.pk: v for v in vehicles}
    groups: dict[UUID, list[Record]] = defaultdict(list)
    tasks: dict[str, str] = {}
    matches: list[Record] = []
    history: list[dict[str, Any]] = []
    summaries = []
    end = min(today, span.end) if span else today
    records = (
        garage.records.filter(
            Q(maintenance__isnull=False) | Q(reading__isnull=False),
            vehicle_id__in=scoped.keys(),
            deleted_at=None,
        )
        .select_related("maintenance", "reading")
        .prefetch_related("maintenance__items")
        .order_by("occurred_at", "client_id")
    )
    for row in records:
        vehicle = scoped[row.vehicle_id]
        day = local_day(row)
        if day > end or (vehicle.purchased_at and day < vehicle.purchased_at):
            continue
        if vehicle.sold_at:
            if day > vehicle.sold_at:
                continue
        elif vehicle.archived_at and row.occurred_at >= vehicle.archived_at:
            continue
        groups[vehicle.pk].append(row)

    for vehicle_id, rows in groups.items():
        vehicle = scoped[vehicle_id]
        positions = _positions(rows, zone)

        previous: Record | None = None
        selected = []
        for row in rows:
            if not hasattr(row, "maintenance"):
                continue
            detail = row.maintenance
            labels = [row.description, *detail.tags, *(i.description for i in detail.items.all())]
            names = {label.strip().lower(): label.strip() for label in labels if label.strip()}
            tasks.update(names)
            if task and task.strip().lower() not in names:
                continue
            if not span or local_day(row) >= span.start:
                selected.append(row)
                history.append(
                    {
                        "vehicle_id": vehicle_id,
                        "client_id": row.client_id,
                        "occurred_at": row.occurred_at,
                        "days": (local_day(row) - local_day(previous)).days if previous else None,
                        "distance_km": _distance(
                            positions, str(previous.client_id), str(row.client_id)
                        )
                        if previous
                        else None,
                    }
                )
            previous = row
        if not selected:
            continue
        matches.extend(selected)
        last = selected[-1]
        latest = next(reversed(positions), None)
        since = (
            _distance(positions, str(last.client_id), latest)
            if latest and latest != str(last.client_id)
            else None
        )
        until = end
        if vehicle.sold_at:
            until = min(end, vehicle.sold_at)
        elif vehicle.archived_at:
            until = min(end, vehicle.archived_at.astimezone(zone).date())
        summaries.append(
            {
                **_summary(selected),
                "vehicle_id": vehicle_id,
                "latest": last.client_id,
                "as_of": until,
                "since_days": (until - local_day(last)).days,
                "since_km": since,
                "through": positions[latest][2] if latest and since is not None else None,
            }
        )
    matches.sort(key=lambda r: r.occurred_at)
    history.sort(key=lambda h: (h["occurred_at"], h["client_id"]))
    if not span and matches:
        span = DateSpan(local_day(matches[0]), local_day(matches[-1]))
    buckets = []
    index = 0
    for bucket in buckets_for_span(span) if span else []:
        start = index
        while index < len(matches) and local_day(matches[index]) <= bucket.end:
            index += 1
        buckets.append({"start": bucket.start, "end": bucket.end, **_summary(matches[start:index])})
    return {
        **_summary(matches),
        "tasks": [tasks[k] for k in sorted(tasks)],
        "currency": garage.currency,
        "granularity": choose_granularity(span) if span else None,
        "buckets": buckets,
        "history": history,
        "vehicles": summaries,
    }
