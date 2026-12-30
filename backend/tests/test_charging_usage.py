import json
from decimal import Decimal
from pathlib import Path
from typing import Any

import pytest

from apps.analytics.charging_usage import EnergyEntry, charging_usage
from apps.analytics.distance import VehiclePeriodDistance

cases = json.loads(
    (Path(__file__).parents[2] / "fixtures/calculations/charging_usage.json").read_text()
)


@pytest.mark.parametrize("case", cases, ids=[c["name"] for c in cases])
def test_usage(case: dict[str, Any]) -> None:
    entries = [
        EnergyEntry(
            at_ms=e.get("at", 50),
            charging="litres" not in e,
            quantity=Decimal(e.get("litres", e.get("kwh")))
            if "litres" in e or "kwh" in e
            else None,
            cost=Decimal(e["cost"]) if "cost" in e else None,
            currency=e.get("currency", "USD"),
            missed=e.get("missed", False),
        )
        for e in case["entries"]
    ]
    distance = VehiclePeriodDistance(
        vehicle_id="v",
        name="Car",
        archived=False,
        estimated=False,
        minimum=False,
        has_discontinuity=case.get("gap", False),
        covered_start=None,
        covered_end=None,
        distance_km=Decimal(case["km"]) if case["km"] else None,
        covered_start_ms=0,
        covered_end_ms=100,
    )
    result = charging_usage(
        entries, case["powertrain"], distance, incomplete=case.get("offline", False)
    )
    *amounts, partial = case["expected"]
    assert (
        result.litres,
        result.kwh,
        result.fuel_cost,
        result.charging_cost,
        result.cost,
        result.cost_per_km,
        result.km_per_kwh,
    ) == tuple(Decimal(x) if x else None for x in amounts)
    assert result.partial == partial
