import json
from decimal import Decimal
from pathlib import Path
from typing import Any

import pytest

from apps.analytics.spend import recorded_costs

CASES = json.loads((Path(__file__).parents[2] / "fixtures/calculations/spend.json").read_text())


@pytest.mark.parametrize("case", CASES, ids=lambda case: case["name"])
def test_recorded_costs(case: dict[str, Any]) -> None:
    costs = recorded_costs(
        (row["type"], Decimal(row["amount"]) if row["amount"] is not None else None)
        for row in case["records"]
    )
    assert list(costs) == [Decimal(x) if x is not None else None for x in case["totals"]]
    assert costs.per_km(Decimal(case["km"]), covered=case["covered"]) == [
        Decimal(x) if x is not None else None for x in case["rates"]
    ]
