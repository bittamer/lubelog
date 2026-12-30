from typing import Any
from uuid import uuid4

import pytest
from django.utils import timezone

from apps.accounts.models import User
from apps.garages.models import Role
from apps.garages.services import ensure_personal_garage
from apps.records.distance import vehicle_distance
from apps.records.models import Record
from apps.vehicles.models import Vehicle

from .conftest import Browser
from .test_corrections import replace

pytestmark = pytest.mark.django_db


def test_observation(browser: Browser, sari: User, owner: User) -> None:
    garage = ensure_personal_garage(sari)
    other = ensure_personal_garage(owner)
    browser.login(sari.username)
    history = f"garages/{garage.pk}/records/"
    url = history + "notes/"
    bike, car, foreign = [
        Vehicle.objects.create(garage=g, name=name, vehicle_class="car", powertrain="combustion")
        for g, name in [(garage, "Avanza"), (garage, "Other"), (other, "Private")]
    ]
    data = dict(
        vehicle_id=str(bike.pk),
        client_id=str(uuid4()),
        occurred_at="2026-10-10T01:00:00Z",
        notes="Brake squeal",
    )
    assert browser.post(url, data | {"notes": "  "}).status_code == 400
    assert browser.post(url, data | {"note": {"tags": ["x" * 101]}}).status_code == 400
    assert browser.post(f"garages/{other.pk}/records/notes/", data).status_code == 404
    for vehicle in [car, foreign, bike]:
        work = Record.objects.create(
            garage=vehicle.garage,
            vehicle=vehicle,
            author=sari,
            record_type="maintenance",
            client_id=uuid4(),
            occurred_at=timezone.now(),
            deleted_at=timezone.now() if vehicle == bike else None,
        )
        assert browser.post(url, data | {"note": {"related_id": str(work.pk)}}).status_code == 400
    assert not bike.records.filter(record_type="note").exists()
    sparse = browser.post(url, data)
    assert sparse.status_code == 201
    assert sparse.json()["reading"] is None
    assert sparse.json()["note"] == {"tags": [], "related_id": None}
    full = data | {
        "client_id": str(uuid4()),
        "note": {"tags": ["rain"], "related_id": sparse.json()["id"]},
        "reading": {"entered_unit": "mi", "entered_value": "100"},
    }
    saved = browser.post(url, full)
    assert saved.status_code == 201
    assert saved.json()["note"] == full["note"]
    assert saved.json()["reading"]["odometer_km"] == "160.9"
    assert browser.post(url, full).json() == saved.json()
    changes: list[dict[str, Any]] = [
        {"notes": "Different"},
        {"note": {"tags": ["rain"]}},
        {"note": {"related_id": sparse.json()["id"]}},
    ]
    for change in changes:
        assert browser.post(url, full | change).status_code == 409
    assert len(vehicle_distance(bike).readings) == 1
    rows = browser.get(history + f"?vehicle_id={bike.pk}").json()["records"]
    assert len(rows) == 2 and saved.json() in rows
    feed = browser.get(f"garages/{garage.pk}/changes/").json()
    assert saved.json() in feed["records"]
    Record.objects.filter(pk=sparse.json()["id"]).update(deleted_at=timezone.now())
    assert browser.post(url, full).json() == saved.json()
    assert browser.post(url, full | {"client_id": str(uuid4())}).status_code == 400
    path = history + saved.json()["id"] + "/?version=1"
    for target in [saved.json()["id"], str(work.pk)]:
        bad = full | {"note": {"related_id": target}}
        assert replace(browser, path, {"note": bad}).status_code == 400
    # An unchanged link may outlive the target. Correcting the text must retain it.
    corrected = full | {"notes": "Squeal in rain"}
    response = replace(browser, path, {"note": corrected})
    assert response.status_code == 200
    assert response.json()["note"] == full["note"]
    assert response.json()["reading"] == saved.json()["reading"]
    assert response.json()["version"] == 2
    assert replace(browser, path, {"note": full}).status_code == 409
    garage.memberships.filter(user=sari).update(role=Role.VIEWER)
    assert browser.post(url, data).status_code == 403
    unsigned = Browser()
    unsigned.session()
    assert unsigned.post(url, data).status_code == 401
