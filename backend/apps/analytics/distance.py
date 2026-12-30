"""Period distance, linear boundary interpolation, coverage and adaptive bucketing.

Mirrored in frontend/lib/features/statistics/domain/period_distance.dart.
Both implementations must agree with fixtures/calculations/period_distance.json.
"""

from collections.abc import Iterable
from dataclasses import dataclass
from datetime import UTC, date, datetime, timedelta, tzinfo
from decimal import Decimal
from fractions import Fraction
from itertools import pairwise
from uuid import UUID
from zoneinfo import ZoneInfo

from apps.garages.models import Garage
from apps.records.distance import DistanceProblem, MeasuredReading, Observation, measure
from apps.records.models import ReadingDetail
from apps.vehicles.models import Vehicle

from .periods import (
    AnalyticsGranularity,
    DateSpan,
    StatsPeriod,
    buckets_for_span,
    choose_granularity,
    resolve_period,
)

EPOCH = datetime(1970, 1, 1, tzinfo=UTC)
EXACT_SCALE = 7
EXACT_FACTOR = 10**EXACT_SCALE


def _epoch_ms(at: datetime) -> int:
    """UTC epoch milliseconds, matching Dart's millisecondsSinceEpoch."""
    delta = at.astimezone(UTC) - EPOCH
    return (delta.days * 86_400 + delta.seconds) * 1000 + delta.microseconds // 1000


def _day_start_ms(day: date, zone: tzinfo) -> int:
    return _epoch_ms(datetime(day.year, day.month, day.day, tzinfo=zone))


def _date_of_ms(ms: int, zone: tzinfo) -> date:
    return (EPOCH + timedelta(milliseconds=ms)).astimezone(zone).date()


def _fraction_to_decimal(value: Fraction) -> Decimal:
    """Round non-negative exact Fraction half away from zero to at most 7 decimal places."""
    if value <= 0:
        return Decimal(0)
    num, den = value.numerator, value.denominator
    scaled = (2 * num * EXACT_FACTOR + den) // (2 * den)
    result = (Decimal(scaled) / Decimal(EXACT_FACTOR)).normalize()
    if result == result.to_integral_value():
        return result.quantize(Decimal(1))
    return result


@dataclass(frozen=True)
class VehicleInput:
    """One vehicle's ownership bounds and readings for period distance calculations."""

    id: str
    observations: tuple[Observation, ...]
    name: str = ""
    purchased_at: date | None = None
    sold_at: date | None = None
    archived_at: datetime | None = None

    @property
    def is_archived(self) -> bool:
        return self.archived_at is not None


@dataclass(frozen=True)
class _Segment:
    start_ms: int
    end_ms: int
    distance: Fraction
    start_id: str
    end_id: str


@dataclass(frozen=True)
class _Gap:
    start_ms: int
    end_ms: int
    problem: DistanceProblem


@dataclass(frozen=True)
class _WindowEval:
    distance: Fraction | None
    estimated: bool
    has_discontinuity: bool
    covered_start_ms: int | None
    covered_end_ms: int | None
    covered_end_at_bound: bool
    boundary_reading_ids: frozenset[str]

    @property
    def minimum(self) -> bool:
        return self.distance is not None and self.has_discontinuity


@dataclass(frozen=True)
class _PreparedVehicle:
    vehicle: VehicleInput
    measured: tuple[MeasuredReading, ...]
    segments: tuple[_Segment, ...]
    gaps: tuple[_Gap, ...]
    owner_start_ms: int | None
    owner_end_ms: int | None
    owner_end_inclusive: bool


def _prepare_vehicle(vehicle: VehicleInput, zone: tzinfo) -> _PreparedVehicle:
    vd = measure(vehicle.observations)
    counted = [row for row in vd.readings if row.distance_km is not None]
    segments: list[_Segment] = []
    gaps: list[_Gap] = []
    for prev, curr in pairwise(counted):
        s0, s1 = _epoch_ms(prev.reading.at), _epoch_ms(curr.reading.at)
        if curr.trip_km is not None:
            segments.append(
                _Segment(
                    start_ms=s0,
                    end_ms=s1,
                    distance=Fraction(curr.trip_km),
                    start_id=prev.reading.id,
                    end_id=curr.reading.id,
                )
            )
        else:
            gaps.append(_Gap(start_ms=s0, end_ms=s1, problem=curr.problem))

    owner_start_ms = (
        _day_start_ms(vehicle.purchased_at, zone) if vehicle.purchased_at is not None else None
    )
    if vehicle.sold_at is not None:
        owner_end_ms: int | None = _day_start_ms(vehicle.sold_at + timedelta(days=1), zone)
        owner_end_inclusive = False
    elif vehicle.archived_at is not None:
        owner_end_ms = _epoch_ms(vehicle.archived_at)
        owner_end_inclusive = True
    else:
        owner_end_ms = None
        owner_end_inclusive = False

    return _PreparedVehicle(
        vehicle=vehicle,
        measured=tuple(vd.readings),
        segments=tuple(segments),
        gaps=tuple(gaps),
        owner_start_ms=owner_start_ms,
        owner_end_ms=owner_end_ms,
        owner_end_inclusive=owner_end_inclusive,
    )


def _clip_bounds(
    prepared: _PreparedVehicle, window_start_ms: int, window_end_ms: int
) -> tuple[int, int, bool] | None:
    eff_start = window_start_ms
    if prepared.owner_start_ms is not None and prepared.owner_start_ms > eff_start:
        eff_start = prepared.owner_start_ms
    eff_end = window_end_ms
    end_inclusive = False
    if prepared.owner_end_ms is not None and prepared.owner_end_ms <= eff_end:
        if prepared.owner_end_ms < eff_end:
            eff_end = prepared.owner_end_ms
            end_inclusive = prepared.owner_end_inclusive
        else:
            end_inclusive = False
    if eff_start > eff_end or (eff_start == eff_end and not end_inclusive):
        return None
    return eff_start, eff_end, end_inclusive


def _evaluate_window(
    prepared: _PreparedVehicle, window_start_ms: int, window_end_ms: int
) -> _WindowEval:
    bounds = _clip_bounds(prepared, window_start_ms, window_end_ms)
    if bounds is None:
        return _WindowEval(None, False, False, None, None, False, frozenset())
    eff_start, eff_end, end_inclusive = bounds

    has_coverage = False
    total = Fraction(0)
    estimated = False
    cov_start: int | None = None
    cov_end: int | None = None
    boundary_ids: set[str] = set()

    for seg in prepared.segments:
        if seg.start_ms == seg.end_ms:
            in_bounds = (
                eff_start <= seg.start_ms <= eff_end
                if end_inclusive
                else eff_start <= seg.start_ms < eff_end
            )
            if in_bounds:
                has_coverage = True
                total += seg.distance
                cov_start = seg.start_ms if cov_start is None else min(cov_start, seg.start_ms)
                cov_end = seg.end_ms if cov_end is None else max(cov_end, seg.end_ms)
            continue

        ov0 = max(seg.start_ms, eff_start)
        ov1 = min(seg.end_ms, eff_end)
        if ov0 < ov1:
            has_coverage = True
            if ov0 == seg.start_ms and ov1 == seg.end_ms:
                total += seg.distance
            else:
                total += seg.distance * Fraction(ov1 - ov0, seg.end_ms - seg.start_ms)
                if seg.distance > 0:
                    estimated = True
                if ov0 > seg.start_ms:
                    boundary_ids.add(seg.start_id)
                if ov1 < seg.end_ms:
                    boundary_ids.add(seg.end_id)
            cov_start = ov0 if cov_start is None else min(cov_start, ov0)
            cov_end = ov1 if cov_end is None else max(cov_end, ov1)

    has_discontinuity = False
    for gap in prepared.gaps:
        if gap.start_ms < gap.end_ms:
            if gap.start_ms < eff_end and gap.end_ms > eff_start:
                has_discontinuity = True
        elif (
            eff_start <= gap.start_ms <= eff_end
            if end_inclusive
            else eff_start <= gap.start_ms < eff_end
        ):
            has_discontinuity = True

    if not has_coverage:
        return _WindowEval(None, False, has_discontinuity, None, None, False, frozenset())

    end_at_bound = cov_end == eff_end and cov_start != cov_end
    return _WindowEval(
        distance=total,
        estimated=estimated,
        has_discontinuity=has_discontinuity,
        covered_start_ms=cov_start,
        covered_end_ms=cov_end,
        covered_end_at_bound=end_at_bound,
        boundary_reading_ids=frozenset(boundary_ids),
    )


def _covered_dates(evaluation: _WindowEval, zone: tzinfo) -> tuple[date | None, date | None]:
    if evaluation.covered_start_ms is None or evaluation.covered_end_ms is None:
        return None, None
    start_d = _date_of_ms(evaluation.covered_start_ms, zone)
    end_ms = (
        evaluation.covered_end_ms - 1
        if evaluation.covered_end_at_bound
        else evaluation.covered_end_ms
    )
    end_d = _date_of_ms(end_ms, zone)
    if end_d < start_d:
        end_d = start_d
    return start_d, end_d


@dataclass(frozen=True)
class DistanceBucket:
    start: date
    end: date
    distance_km: Decimal | None
    estimated: bool
    minimum: bool
    has_discontinuity: bool


@dataclass(frozen=True)
class VehiclePeriodDistance:
    vehicle_id: str
    name: str
    archived: bool
    distance_km: Decimal | None
    estimated: bool
    minimum: bool
    has_discontinuity: bool
    covered_start: date | None
    covered_end: date | None
    covered_start_ms: int | None = None
    covered_end_ms: int | None = None
    # Exact ownership-clipped boundaries, because calendar dates alone hide missing hours. True for
    # a vehicle outside its ownership, which contributes neither distance nor spending.
    covers_window: bool = False


@dataclass(frozen=True)
class PeriodReading:
    vehicle_id: str
    measured: MeasuredReading
    boundary: bool


@dataclass(frozen=True)
class PeriodDistance:
    start: date | None
    end: date | None
    granularity: AnalyticsGranularity
    distance_km: Decimal | None
    estimated: bool
    minimum: bool
    has_discontinuity: bool
    covered_start: date | None
    covered_end: date | None
    buckets: tuple[DistanceBucket, ...]
    vehicles: tuple[VehiclePeriodDistance, ...]
    readings: tuple[PeriodReading, ...]


def _all_time_span(prepared_list: list[_PreparedVehicle], zone: tzinfo) -> DateSpan | None:
    min_date: date | None = None
    max_date: date | None = None

    def record_date(d: date) -> None:
        nonlocal min_date, max_date
        min_date = d if min_date is None else min(min_date, d)
        max_date = d if max_date is None else max(max_date, d)

    for prepared in prepared_list:
        for seg in prepared.segments:
            ov0 = (
                max(seg.start_ms, prepared.owner_start_ms)
                if prepared.owner_start_ms is not None
                else seg.start_ms
            )
            ov1 = (
                min(seg.end_ms, prepared.owner_end_ms)
                if prepared.owner_end_ms is not None
                else seg.end_ms
            )
            if seg.start_ms == seg.end_ms:
                if ov0 <= ov1:
                    d = _date_of_ms(seg.start_ms, zone)
                    record_date(d)
            elif ov0 < ov1:
                record_date(_date_of_ms(ov0, zone))
                end_at_bound = (
                    prepared.owner_end_ms is not None
                    and ov1 == prepared.owner_end_ms
                    and not prepared.owner_end_inclusive
                )
                record_date(_date_of_ms(ov1 - 1 if end_at_bound else ov1, zone))

    if min_date is not None and max_date is not None:
        return DateSpan(min_date, max_date)

    # Fall back to any reading dates if there are no continuous segments yet.
    for prepared in prepared_list:
        for row in prepared.measured:
            ms = _epoch_ms(row.reading.at)
            if prepared.owner_start_ms is not None and ms < prepared.owner_start_ms:
                continue
            if prepared.owner_end_ms is not None and (
                ms > prepared.owner_end_ms
                if prepared.owner_end_inclusive
                else ms >= prepared.owner_end_ms
            ):
                continue
            record_date(_date_of_ms(ms, zone))

    if min_date is not None and max_date is not None:
        return DateSpan(min_date, max_date)
    return None


def compute_period_distance(
    vehicles: Iterable[VehicleInput],
    *,
    start: date | None,
    end: date | None,
    active_only: bool = False,
    zone: tzinfo = UTC,
) -> PeriodDistance:
    """Compute period distance, coverage, adaptive buckets and source readings."""
    selected = [v for v in vehicles if not (active_only and v.is_archived)]
    prepared_list = [_prepare_vehicle(v, zone) for v in selected]

    if start is None or end is None:
        span = _all_time_span(prepared_list, zone)
    else:
        if start > end:
            raise ValueError("start must be on or before end.")
        span = DateSpan(start, end)

    if span is None:
        return PeriodDistance(
            start=None,
            end=None,
            granularity=AnalyticsGranularity.DAILY,
            distance_km=None,
            estimated=False,
            minimum=False,
            has_discontinuity=False,
            covered_start=None,
            covered_end=None,
            buckets=(),
            vehicles=tuple(
                VehiclePeriodDistance(
                    vehicle_id=p.vehicle.id,
                    name=p.vehicle.name,
                    archived=p.vehicle.is_archived,
                    distance_km=None,
                    estimated=False,
                    minimum=False,
                    has_discontinuity=False,
                    covered_start=None,
                    covered_end=None,
                )
                for p in prepared_list
            ),
            readings=(),
        )

    granularity = choose_granularity(span)
    window_start_ms = _day_start_ms(span.start, zone)
    window_end_ms = _day_start_ms(span.end + timedelta(days=1), zone)

    total_exact = Fraction(0)
    has_any = False
    any_estimated = False
    any_discontinuity = False
    cov_start_all: date | None = None
    cov_end_all: date | None = None
    vehicle_summaries: list[VehiclePeriodDistance] = []
    period_readings: list[PeriodReading] = []

    for prepared in prepared_list:
        ev = _evaluate_window(prepared, window_start_ms, window_end_ms)
        bounds = _clip_bounds(prepared, window_start_ms, window_end_ms)
        v_cov_start, v_cov_end = _covered_dates(ev, zone)
        if ev.distance is not None:
            has_any = True
            total_exact += ev.distance
            any_estimated = any_estimated or ev.estimated
            if v_cov_start is not None:
                cov_start_all = (
                    v_cov_start if cov_start_all is None else min(cov_start_all, v_cov_start)
                )
            if v_cov_end is not None:
                cov_end_all = v_cov_end if cov_end_all is None else max(cov_end_all, v_cov_end)
        if ev.has_discontinuity:
            any_discontinuity = True

        vehicle_summaries.append(
            VehiclePeriodDistance(
                vehicle_id=prepared.vehicle.id,
                name=prepared.vehicle.name,
                archived=prepared.vehicle.is_archived,
                distance_km=None if ev.distance is None else _fraction_to_decimal(ev.distance),
                estimated=ev.estimated,
                minimum=ev.minimum,
                has_discontinuity=ev.has_discontinuity,
                covered_start=v_cov_start,
                covered_end=v_cov_end,
                covered_start_ms=ev.covered_start_ms,
                covered_end_ms=ev.covered_end_ms,
                covers_window=bounds is None
                or (
                    not ev.has_discontinuity
                    and ev.covered_start_ms == bounds[0]
                    and ev.covered_end_at_bound
                ),
            )
        )

        # Collect readings inside the clipped period plus any flanking boundary readings.
        in_window_ids: set[str] = set()
        if bounds is not None:
            eff_start, eff_end, end_inclusive = bounds
            for row in prepared.measured:
                ms = _epoch_ms(row.reading.at)
                in_bounds = (
                    eff_start <= ms <= eff_end if end_inclusive else eff_start <= ms < eff_end
                )
                if in_bounds:
                    in_window_ids.add(row.reading.id)
                    period_readings.append(
                        PeriodReading(vehicle_id=prepared.vehicle.id, measured=row, boundary=False)
                    )
        for row in prepared.measured:
            if row.reading.id in ev.boundary_reading_ids and row.reading.id not in in_window_ids:
                period_readings.append(
                    PeriodReading(vehicle_id=prepared.vehicle.id, measured=row, boundary=True)
                )

    period_readings.sort(
        key=lambda item: (item.measured.reading.at, item.measured.reading.id),
        reverse=True,
    )

    buckets: list[DistanceBucket] = []
    for bucket_span in buckets_for_span(span, granularity):
        b_start_ms = _day_start_ms(bucket_span.start, zone)
        b_end_ms = _day_start_ms(bucket_span.end + timedelta(days=1), zone)
        b_total = Fraction(0)
        b_has = False
        b_est = False
        b_disc = False
        for prepared in prepared_list:
            ev = _evaluate_window(prepared, b_start_ms, b_end_ms)
            if ev.distance is not None:
                b_has = True
                b_total += ev.distance
                b_est = b_est or ev.estimated
            if ev.has_discontinuity:
                b_disc = True
        buckets.append(
            DistanceBucket(
                start=bucket_span.start,
                end=bucket_span.end,
                distance_km=_fraction_to_decimal(b_total) if b_has else None,
                estimated=b_est if b_has else False,
                minimum=b_has and b_disc,
                has_discontinuity=b_disc,
            )
        )

    return PeriodDistance(
        start=span.start,
        end=span.end,
        granularity=granularity,
        distance_km=_fraction_to_decimal(total_exact) if has_any else None,
        estimated=any_estimated if has_any else False,
        minimum=has_any and any_discontinuity,
        has_discontinuity=any_discontinuity,
        covered_start=cov_start_all,
        covered_end=cov_end_all,
        buckets=tuple(buckets),
        vehicles=tuple(vehicle_summaries),
        readings=tuple(period_readings),
    )


def resolve_zone(name: str) -> tuple[str, tzinfo]:
    """Resolve an IANA time zone name, falling back to UTC when unknown."""
    try:
        return name, ZoneInfo(name)
    except (KeyError, ValueError, OSError):
        return "UTC", UTC


def garage_distance_analytics(
    garage: Garage,
    *,
    preset: StatsPeriod,
    today: date,
    custom_start: date | None = None,
    custom_end: date | None = None,
    vehicle: Vehicle | None = None,
    active_only: bool = False,
    time_zone: str = "UTC",
) -> tuple[str, PeriodDistance, dict[str, ReadingDetail]]:
    """Load readings from the database and compute period distance for a garage or vehicle."""
    tz_name, zone = resolve_zone(time_zone)
    span = resolve_period(preset, today, custom_start=custom_start, custom_end=custom_end)

    if vehicle is not None:
        vehicles_qs = [vehicle]
        effective_active_only = False
    else:
        qs = garage.vehicles.all()
        if active_only:
            qs = qs.filter(archived_at=None)
        vehicles_qs = list(qs)
        effective_active_only = active_only

    vehicle_ids = [v.pk for v in vehicles_qs]
    details = (
        ReadingDetail.objects.filter(
            record__garage=garage,
            record__vehicle_id__in=vehicle_ids,
            record__deleted_at=None,
        )
        .select_related("record")
        .order_by("record__occurred_at")
    )

    by_vehicle: dict[UUID, list[Observation]] = {v.pk: [] for v in vehicles_qs}
    details_by_client_id: dict[str, ReadingDetail] = {}
    for detail in details:
        cid = str(detail.record.client_id)
        details_by_client_id[cid] = detail
        occurred = detail.record.occurred_at
        ms_occurred = occurred.replace(microsecond=occurred.microsecond // 1000 * 1000)
        by_vehicle[detail.record.vehicle_id].append(
            Observation.entered(
                id=cid,
                at=ms_occurred,
                value=detail.entered_value,
                unit=detail.entered_unit,
                change=detail.meter_change,
                end=detail.meter_end_value,
            )
        )

    inputs = [
        VehicleInput(
            id=str(v.pk),
            name=v.name,
            purchased_at=v.purchased_at,
            sold_at=v.sold_at,
            archived_at=v.archived_at,
            observations=tuple(by_vehicle[v.pk]),
        )
        for v in vehicles_qs
    ]

    result = compute_period_distance(
        inputs,
        start=None if span is None else span.start,
        end=None if span is None else span.end,
        active_only=effective_active_only,
        zone=zone,
    )
    return tz_name, result, details_by_client_id
