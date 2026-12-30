"""Period distance analytics: shared Dart/Python fixtures, presets and API behavior."""

import json
import uuid
from datetime import UTC, date, datetime, timedelta, timezone
from decimal import Decimal
from itertools import pairwise
from pathlib import Path
from typing import Any

import pytest

from apps.accounts.models import User
from apps.analytics.distance import VehicleInput, compute_period_distance
from apps.analytics.periods import (
    AnalyticsGranularity,
    DateSpan,
    StatsPeriod,
    buckets_for_span,
    choose_granularity,
    resolve_period,
)
from apps.garages.services import ensure_personal_garage
from apps.records.distance import Observation
from apps.records.services import create_reading
from apps.vehicles.models import Powertrain, Vehicle, VehicleClass
from apps.vehicles.services import create_vehicle

from .conftest import PASSWORD, Browser

CASES = json.loads(
    (Path(__file__).parents[2] / "fixtures/calculations/period_distance.json").read_text()
)["cases"]


def _exact(value: str | None) -> Decimal | None:
    return None if value is None else Decimal(value)


def _date(value: str | None) -> date | None:
    return None if value is None else date.fromisoformat(value)


def _observed(entry: dict[str, Any]) -> Observation:
    end = entry.get("end")
    return Observation.entered(
        id=entry["id"],
        at=datetime.fromisoformat(entry["at"]),
        value=Decimal(entry["value"]),
        unit=entry["unit"],
        change=entry.get("change", "none"),
        end=None if end is None else Decimal(end),
    )


def _vehicle_input(entry: dict[str, Any], *, reverse_readings: bool = False) -> VehicleInput:
    raw = entry["readings"][::-1] if reverse_readings else entry["readings"]
    archived = entry.get("archived_at")
    return VehicleInput(
        id=entry["id"],
        name=entry.get("name", entry["id"]),
        purchased_at=_date(entry.get("purchased_at")),
        sold_at=_date(entry.get("sold_at")),
        archived_at=None if archived is None else datetime.fromisoformat(archived),
        observations=tuple(_observed(r) for r in raw),
    )


@pytest.mark.parametrize("case", CASES, ids=lambda case: case["name"])
def test_shared_period_distance_cases(case: dict[str, Any]) -> None:
    offset_minutes = case.get("utc_offset_minutes", 0)
    zone = timezone(timedelta(minutes=offset_minutes)) if offset_minutes else UTC
    active_only = case.get("active_only", False)
    expected = case["expected"]

    for reverse in (False, True):
        vehicles = [_vehicle_input(v, reverse_readings=reverse) for v in case["vehicles"]]
        result = compute_period_distance(
            vehicles,
            start=_date(case["start"]),
            end=_date(case["end"]),
            active_only=active_only,
            zone=zone,
        )
        assert result.distance_km == _exact(expected["distance_km"])
        assert result.estimated is expected["estimated"]
        assert result.minimum is expected["minimum"]
        assert result.has_discontinuity is expected["has_discontinuity"]
        assert result.covered_start == _date(expected["covered_start"])
        assert result.covered_end == _date(expected["covered_end"])
        assert result.granularity.value == expected["granularity"]
        assert [
            {
                "start": b.start.isoformat(),
                "end": b.end.isoformat(),
                "distance_km": None if b.distance_km is None else str(b.distance_km),
                "estimated": b.estimated,
                "minimum": b.minimum,
            }
            for b in result.buckets
        ] == expected["buckets"]


def test_period_presets_and_granularity_thresholds() -> None:
    today = date(2026, 12, 30)
    assert resolve_period(StatsPeriod.THIS_MONTH, today) == DateSpan(date(2026, 12, 1), today)
    assert resolve_period(StatsPeriod.LAST_MONTH, today) == DateSpan(
        date(2026, 11, 1), date(2026, 11, 30)
    )
    assert resolve_period(StatsPeriod.LAST_3_MONTHS, today) == DateSpan(date(2026, 10, 1), today)
    assert resolve_period(StatsPeriod.LAST_6_MONTHS, today) == DateSpan(date(2026, 7, 1), today)
    assert resolve_period(StatsPeriod.LAST_12_MONTHS, today) == DateSpan(date(2026, 1, 1), today)
    assert resolve_period(StatsPeriod.THIS_YEAR, today) == DateSpan(date(2026, 1, 1), today)
    assert resolve_period(StatsPeriod.ALL_TIME, today) is None
    assert resolve_period(
        StatsPeriod.CUSTOM,
        today,
        custom_start=date(2026, 5, 1),
        custom_end=date(2026, 5, 15),
    ) == DateSpan(date(2026, 5, 1), date(2026, 5, 15))

    # Year wrap for LAST_MONTH and LAST_6_MONTHS in January.
    jan = date(2026, 1, 15)
    assert resolve_period(StatsPeriod.LAST_MONTH, jan) == DateSpan(
        date(2025, 12, 1), date(2025, 12, 31)
    )
    assert resolve_period(StatsPeriod.LAST_6_MONTHS, jan) == DateSpan(date(2025, 8, 1), jan)

    # Exact adaptive granularity boundaries.
    assert choose_granularity(DateSpan(date(2026, 1, 1), date(2026, 1, 31))) is (
        AnalyticsGranularity.DAILY
    )
    assert choose_granularity(DateSpan(date(2026, 1, 1), date(2026, 2, 1))) is (
        AnalyticsGranularity.WEEKLY
    )
    assert choose_granularity(DateSpan(date(2026, 1, 1), date(2026, 4, 30))) is (
        AnalyticsGranularity.WEEKLY
    )
    assert choose_granularity(DateSpan(date(2026, 1, 1), date(2026, 5, 1))) is (
        AnalyticsGranularity.MONTHLY
    )
    assert choose_granularity(DateSpan(date(2024, 1, 1), date(2025, 12, 31))) is (
        AnalyticsGranularity.MONTHLY
    )
    assert choose_granularity(DateSpan(date(2024, 1, 1), date(2026, 1, 1))) is (
        AnalyticsGranularity.YEARLY
    )

    # Buckets partition any range contiguously.
    span = DateSpan(date(2026, 10, 1), date(2026, 12, 30))
    buckets = buckets_for_span(span)
    assert buckets[0].start == span.start
    assert buckets[-1].end == span.end
    for prev, curr in pairwise(buckets):
        assert curr.start == prev.end + timedelta(days=1)


def _add_reading(
    garage: Any,
    actor: User,
    vehicle: Vehicle,
    at: str,
    value: str,
    *,
    unit: str = "km",
    change: str = "none",
    end: str | None = None,
) -> str:
    cid = uuid.uuid4()
    create_reading(
        garage,
        actor=actor,
        vehicle_id=vehicle.pk,
        client_id=cid,
        occurred_at=datetime.fromisoformat(at),
        entered_value=Decimal(value),
        entered_unit=unit,
        meter_change=change,
        meter_end_value=None if end is None else Decimal(end),
    )
    return str(cid)


@pytest.mark.django_db
def test_distance_analytics_api_endpoint_and_isolation(browser: Browser, sari: User) -> None:
    garage = ensure_personal_garage(sari)
    avanza = create_vehicle(
        garage,
        actor=sari,
        name="Avanza",
        vehicle_class=VehicleClass.CAR,
        powertrain=Powertrain.COMBUSTION,
    )
    vario = create_vehicle(
        garage,
        actor=sari,
        name="Vario 125",
        vehicle_class=VehicleClass.MOTORCYCLE,
        powertrain=Powertrain.COMBUSTION,
        purchased_at=date(2026, 1, 1),
        sold_at=date(2026, 3, 31),
    )
    r_before = _add_reading(garage, sari, avanza, "2025-12-27T00:00:00Z", "10000")
    r_mid = _add_reading(garage, sari, avanza, "2026-01-06T00:00:00Z", "10100")
    r_after = _add_reading(garage, sari, avanza, "2026-02-05T00:00:00Z", "10400")
    _add_reading(garage, sari, vario, "2026-01-01T00:00:00Z", "5000")
    _add_reading(garage, sari, vario, "2026-02-01T00:00:00Z", "5200")
    Vehicle.objects.filter(pk=vario.pk).update(archived_at=datetime(2026, 4, 1, tzinfo=UTC))

    # Unauthenticated request is rejected.
    url = f"garages/{garage.pk}/analytics/distance/"
    assert browser.get(url).status_code == 401

    browser.login()

    # Custom period for January 2026 with both vehicles (includes archived vario).
    resp = browser.get(f"{url}?period=custom&start=2026-01-01&end=2026-01-31&time_zone=UTC")
    assert resp.status_code == 200, resp.content
    data = resp.json()
    assert data["period"] == "custom"
    assert data["granularity"] == "daily"
    # Avanza: 50 (Jan 1..6) + 260 (Jan 6..Feb 1) = 310; Vario: 200 -> 510.0 km.
    assert data["distance_km"] == "510.0"
    assert data["estimated"] is True
    assert data["minimum"] is False
    assert data["covered_start"] == "2026-01-01"
    assert data["covered_end"] == "2026-01-31"
    assert len(data["buckets"]) == 31
    assert len(data["vehicles"]) == 2

    # Flanking boundary readings of Avanza are surfaced with boundary=True so UI can drill down.
    by_id = {row["client_id"]: row for row in data["readings"]}
    assert by_id[r_mid]["boundary"] is False
    assert by_id[r_before]["boundary"] is True
    assert by_id[r_after]["boundary"] is True

    # active_only excludes archived Vario.
    active_resp = browser.get(
        f"{url}?period=custom&start=2026-01-01&end=2026-01-31&active_only=true&time_zone=UTC"
    )
    assert active_resp.status_code == 200
    active_data = active_resp.json()
    assert active_data["distance_km"] == "310.0"
    assert [v["vehicle_id"] for v in active_data["vehicles"]] == [str(avanza.pk)]

    # Single vehicle filter works even for an archived vehicle.
    vario_resp = browser.get(
        f"{url}?period=custom&start=2026-01-01&end=2026-01-31&vehicle_id={vario.pk}"
    )
    assert vario_resp.status_code == 200
    assert vario_resp.json()["distance_km"] == "200.0"

    # Invalid custom range returns 400.
    assert browser.get(f"{url}?period=custom&start=2026-02-01&end=2026-01-01").status_code == 400
    assert browser.get(f"{url}?period=custom").status_code == 400
    for day in ("0001-01-01", "9999-12-31"):
        assert browser.get(f"{url}?period=custom&start={day}&end={day}").status_code == 400

    # Garage isolation: another user cannot read Sari's garage analytics.
    other = User.objects.create_user("budi", PASSWORD)
    ensure_personal_garage(other)
    other_browser = Browser()
    other_browser.login("budi")
    assert other_browser.get(url).status_code == 404
    assert browser.get(f"{url}?vehicle_id={uuid.uuid4()}").status_code == 404
