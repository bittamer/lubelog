"""Records as the app with device schema 10 sends them. Phones keep such entries for weeks.

Do not bring these bodies up to date. A change that breaks one strands unsent work on a phone, and
one that no longer recognizes a repeat adds the record a second time.
"""

from typing import Any
from uuid import uuid4

import pytest

from apps.accounts.models import User
from apps.garages.services import ensure_personal_garage
from apps.records.models import Record
from apps.vehicles.models import Vehicle

from .conftest import Browser

pytestmark = pytest.mark.django_db
READING = {"entered_value": "18742", "entered_unit": "km"}
MONEY = {"total_amount": "5000", "currency": "IDR"}
SENT: dict[str, dict[str, Any]] = {
    "readings": {**READING, "meter_change": "none", "notes": ""},
    "notes": {"notes": "Rain", "note": {"tags": ["trip"]}, "reading": READING},
    "maintenance": {
        **MONEY,
        "description": "Oil change",
        "notes": "",
        "maintenance": {
            "category": "service",
            "workshop": "",
            "tags": [],
            "items": [{"description": "Oil", "amount": "4000"}],
        },
        "reading": READING,
    },
    "fuel": {
        **MONEY,
        "notes": "",
        "fuel": {
            "unit": "litre",
            "volume": "3.5",
            "unit_price": None,
            "grade": "",
            "station": "",
            "fill": "full",
            "missed": False,
            "calculated": "none",
        },
        "reading": READING,
    },
    "charging": {
        **MONEY,
        "notes": "",
        "charging": {"location": "home", "energy_kwh": "4.2"},
        "reading": READING,
    },
    "expenses": {
        **MONEY,
        "notes": "",
        "expense": {"category": "parking", "label": ""},
        "reading": READING,
    },
}


@pytest.mark.parametrize("kind", SENT)
def test_an_older_app_still_adds_a_record_once(kind: str, sari: User, browser: Browser) -> None:
    garage = ensure_personal_garage(sari)
    assert browser.login(sari.username).status_code == 200
    vehicle = Vehicle.objects.create(
        garage=garage, name="Outlander", vehicle_class="car", powertrain="plug_in_hybrid"
    )
    body = {
        "client_id": str(uuid4()),
        "vehicle_id": str(vehicle.pk),
        "occurred_at": "2026-10-10T01:00:00.125Z",
        **SENT[kind],
    }
    address = f"garages/{garage.pk}/records/{kind}/"
    first, again = browser.post(address, body), browser.post(address, body)
    assert (first.status_code, again.status_code) == (201, 200), first.json()
    assert again.json() == first.json()
    assert Record.objects.count() == 1
