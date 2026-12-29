"""Vehicle distance across meter changes. The Dart tests read the same examples.

test_records.py covers the same over the API."""

import json
import random
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from pathlib import Path
from typing import Any

import pytest

from apps.records.distance import DistanceProblem, Observation, VehicleDistance, measure
from apps.records.models import MeterChange

CASES = json.loads(
    (Path(__file__).parents[2] / "fixtures/calculations/vehicle_distance.json").read_text()
)["cases"]
START = datetime(2026, 1, 1, tzinfo=UTC)


def observed(entry: dict[str, Any]) -> Observation:
    end = entry.get("end")
    return Observation.entered(
        id=entry["id"],
        at=datetime.fromisoformat(entry["at"]),
        value=Decimal(entry["value"]),
        unit=entry["unit"],
        change=entry.get("change", "none"),
        end=None if end is None else Decimal(end),
    )


def exact(value: str | None) -> Decimal | None:
    return None if value is None else Decimal(value)


@pytest.mark.parametrize("case", CASES, ids=lambda case: case["name"])
def test_the_shared_cases(case: dict[str, Any]) -> None:
    for order in (case["readings"], case["readings"][::-1]):
        result = measure(observed(entry) for entry in order)
        assert [
            (row.reading.id, row.trip_km, row.distance_km, row.problem) for row in result.readings
        ] == [
            (row["id"], exact(row["trip"]), exact(row["distance"]), row["problem"])
            for row in case["expected"]
        ]
        assert result.distance_km == exact(case["distance"])
        assert result.complete is case["complete"]
        assert (result.readings[-1].reading.id if result.readings else None) == case["odometer"]


def random_history(chance: random.Random, length: int) -> list[Observation]:
    """Readings, changes and mistakes in any combination."""
    history = []
    for step in range(length):
        change = chance.choice([MeterChange.NONE] * 6 + list(MeterChange))
        value = Decimal(chance.randrange(1000)) / 10
        end = Decimal(chance.randrange(1000)) / 10 if chance.random() < 0.8 else None
        if change is MeterChange.ROLLOVER:
            end = value + Decimal(chance.randrange(1, 1000)) / 10
        elif change is MeterChange.NONE:
            end = None
        unit = chance.choice(["km", "km", "mi"])
        at = START + timedelta(days=step)
        history.append(Observation.entered(f"{step:03}", at, value, unit, change, end))
    return history


def test_no_history_has_a_negative_trip_or_a_shrinking_total() -> None:
    chance = random.Random(16)
    for _ in range(2000):
        result = measure(random_history(chance, chance.randrange(1, 9)))
        totals = [row.distance_km for row in result.readings if row.distance_km is not None]
        assert totals == sorted(totals)
        assert all(row.trip_km is None or row.trip_km >= 0 for row in result.readings)
        # Whatever happened before, the last reading is what the odometer shows.
        assert result.readings[-1].problem is not DistanceProblem.OUT_OF_LINE
        assert result.distance_km == totals[-1]


def test_an_inconsistent_backdated_reading_changes_nothing_but_itself() -> None:
    chance = random.Random(16)

    def without(result: VehicleDistance, id: str) -> list[Any]:
        return [row for row in result.readings if row.reading.id != id]

    for _ in range(500):
        values = sorted(chance.sample(range(100, 900), chance.randrange(1, 6)))
        history = [
            Observation(str(step), START + timedelta(days=step), Decimal(value))
            for step, value in enumerate(values)
        ]
        # Before any of them, and beyond both neighbours.
        gap = chance.randrange(len(values))
        wrong = values[gap] + 5000 if gap == 0 or chance.random() < 0.5 else values[gap - 1] - 50
        late = Observation("late", START + timedelta(days=gap, hours=-1), Decimal(wrong))
        before, after = measure(history), measure([*history, late])
        assert without(after, "late") == before.readings
        assert after.distance_km == before.distance_km
        [added] = [row for row in after.readings if row.reading.id == "late"]
        assert (added.trip_km, added.distance_km) == (None, None)
        assert added.problem is DistanceProblem.OUT_OF_LINE
