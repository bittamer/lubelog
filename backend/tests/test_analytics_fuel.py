import json
from datetime import UTC, datetime
from decimal import Decimal
from pathlib import Path
from typing import Any
from uuid import uuid4

import pytest

from apps.accounts.models import User
from apps.analytics.fuel import Fill, fuel_report
from apps.garages.services import ensure_personal_garage
from apps.records.distance import Observation
from apps.vehicles.models import Vehicle

from .conftest import PASSWORD, Browser

CASES = json.loads(
    (Path(__file__).parents[2] / "fixtures/calculations/fuel_economy.json").read_text()
)


@pytest.mark.parametrize("case", CASES, ids=[c["name"] for c in CASES])
def test_economy(case: dict[str, Any]) -> None:
    readings = []
    fills = []
    for i, row in enumerate(case["fills"]):
        at = datetime(2026, 1, i + 1, tzinfo=UTC)
        if "km" in row:
            readings.append(
                Observation.entered(
                    str(i), at, Decimal(row["km"]), "km", row.get("change", "none"), None
                )
            )
        fills.append(
            Fill(
                str(i),
                at,
                Decimal(row["volume"]) if "volume" in row else None,
                row.get("unit", "litre"),
                row.get("grade", ""),
                row.get("fill", "full"),
                row.get("missed", False),
                Decimal(row["price"]) if "price" in row else None,
                "IDR",
            )
        )
    report = fuel_report(
        fills[::-1], readings, start=datetime(2026, 1, case.get("start", 1), tzinfo=UTC)
    )
    assert report.distance_km == (Decimal(case["km"]) if case["km"] else None)
    assert report.litres == (Decimal(case["litres"]) if case["litres"] else None)
    assert [r.grade for r in report.intervals] == case["grades"]
    assert [r.client_ids for r in report.intervals] == case["sources"]
    assert [(p.grade, p.amount, p.litres) for p in report.prices] == [
        (g, Decimal(a), Decimal(v)) for g, a, v in case.get("prices", [])
    ]


@pytest.mark.django_db
def test_fuel_scope(browser: Browser, sari: User) -> None:
    garage = ensure_personal_garage(sari)
    vehicle = Vehicle.objects.create(
        garage=garage, name="Car", vehicle_class="car", powertrain="combustion"
    )
    path = f"garages/{garage.pk}/analytics/fuel/"
    assert browser.get(path).status_code == 401
    browser.login(sari.username)
    assert browser.get(f"garages/{uuid4()}/analytics/fuel/").status_code == 404
    assert browser.get(path + f"?vehicle_id={uuid4()}").status_code == 404
    assert browser.get(path + "?period=custom").status_code == 400
    ids = []
    for day in (1, 2):
        ids.append(str(uuid4()))
        result = browser.post(
            f"garages/{garage.pk}/records/fuel/",
            dict(
                client_id=ids[-1],
                vehicle_id=str(vehicle.pk),
                occurred_at=f"2026-12-0{day}T08:00:00Z",
                fuel=dict(unit="litre", volume="5", unit_price="10", fill="full"),
                currency="IDR",
                reading=dict(entered_value=str(day * 100), entered_unit="km"),
            ),
        )
        assert result.status_code == 201, result.content
    query = path + "?period=custom&start=2026-12-02&end=2026-12-02"
    data = browser.get(query).json()[0]
    assert Decimal(data["distance_km"]) == 100
    assert data["intervals"][0]["client_ids"] == ids
    assert data["prices"][0]["client_ids"] == ids[1:]
    vehicle.powertrain = "plug_in_hybrid"
    vehicle.save()
    assert browser.get(query).json()[0]["distance_km"] is None
    vehicle.archived_at = datetime(2026, 12, 3, tzinfo=UTC)
    vehicle.save()
    assert browser.get(query + "&active_only=true").json() == []
    assert browser.get(query + f"&vehicle_id={vehicle.pk}").json()[0]["prices"]
    other = User.objects.create_user("budi", PASSWORD)
    ensure_personal_garage(other)
    outsider = Browser()
    outsider.login("budi")
    assert outsider.get(query).status_code == 404
