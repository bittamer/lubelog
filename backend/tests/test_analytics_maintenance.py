import json
from pathlib import Path
from uuid import uuid4

import pytest

from apps.accounts.models import User
from apps.garages.models import Garage
from apps.vehicles.models import Vehicle

from . import test_records as records
from .conftest import Browser
from .test_maintenance import visit
from .test_records import SignIn, reading, readings, timeline

garage, vehicle, mine = records.garage, records.vehicle, records.mine
sign_in, budi = records.sign_in, records.budi
pytestmark = pytest.mark.django_db


def test_maintenance(mine: Browser, garage: Garage, vehicle: Vehicle) -> None:
    case = json.loads(
        (Path(__file__).parents[2] / "fixtures/calculations/maintenance_stats.json").read_text()
    )
    for row in case["visits"]:
        body = visit(
            vehicle,
            occurred_at=row["date"] + "T12:00:00Z",
            description=row["description"],
            maintenance={
                "category": "service",
                "tags": row.get("tags", []),
                "items": [{"description": name, "amount": "5"} for name in row.get("items", [])],
            },
        )
        if "km" in row:
            body["reading"] = {"entered_value": row["km"], "entered_unit": "km"}
        if "total" in row:
            body.update(total_amount=row["total"], currency="IDR")
        assert mine.post(timeline(garage) + "maintenance/", body).status_code == 201
    latest = case["latest"]
    assert (
        mine.post(
            readings(garage),
            reading(vehicle, occurred_at=latest["date"] + "T12:00:00Z", entered_value=latest["km"]),
        ).status_code
        == 201
    )
    url = f"garages/{garage.pk}/analytics/maintenance/?period=custom"
    url += f"&start={case['start']}&end={case['end']}&task={case['task']}"
    data = mine.get(url).json()
    expected = case["expected"]
    for key in ("visits", "unknown", "total"):
        assert data[key] == expected[key]
    assert [v["days"] for v in data["history"]] == expected["days"]
    assert [v["distance_km"] for v in data["history"]] == expected["km"]
    assert [v["visits"] for v in data["buckets"]] == expected["counts"]
    assert data["vehicles"][0]["since_days"] == expected["since_days"]
    assert data["vehicles"][0]["since_km"] == expected["since_km"]
    assert data["vehicles"][0]["through"] == latest["date"]
    Vehicle.objects.filter(pk=vehicle.pk).update(archived_at="2024-04-01T00:00:00Z")
    assert mine.get(url).json()["visits"] == 2
    assert mine.get(url + "&active_only=true").json()["total"] is None


def test_scope(mine: Browser, garage: Garage, budi: User, sign_in: SignIn) -> None:
    url = f"garages/{garage.pk}/analytics/maintenance/"
    assert Browser().get(url).status_code == 401
    assert sign_in(budi).get(url).status_code == 404
    assert mine.get(f"{url}?vehicle_id={uuid4()}").status_code == 404
    assert mine.get(url + "?period=custom").status_code == 400


def test_unresolved_meter_change_and_separate_vehicles(
    mine: Browser, garage: Garage, vehicle: Vehicle
) -> None:
    other = records.add_vehicle(garage, "Avanza")
    for v in (vehicle, other):
        body = visit(v, reading={"entered_value": "900", "entered_unit": "km"})
        assert mine.post(timeline(garage) + "maintenance/", body).status_code == 201
    reset = reading(
        vehicle, occurred_at="2024-01-04T00:00:00Z", entered_value="0", meter_change="replacement"
    )
    assert mine.post(readings(garage), reset).status_code == 201
    body = visit(
        vehicle,
        occurred_at="2024-01-09T00:00:00Z",
        reading={"entered_value": "50", "entered_unit": "km"},
    )
    assert mine.post(timeline(garage) + "maintenance/", body).status_code == 201
    url = f"garages/{garage.pk}/analytics/maintenance/?period=all_time"
    data = mine.get(url).json()
    assert data["total"] is None
    assert [v["days"] for v in data["history"]] == [None, None, 6]
    assert all(v["distance_km"] is None for v in data["history"])
    assert all(v["since_km"] is None for v in data["vehicles"])
    assert mine.get(f"{url}&vehicle_id={other.pk}").json()["visits"] == 1
