"""Conflict, replay vs independent duplicate, and refusal-reassignment API behavior."""

from datetime import UTC, datetime
from uuid import uuid4

import pytest
from django.core.files.uploadedfile import SimpleUploadedFile

from apps.accounts.models import User
from apps.garages.models import Garage, GarageMembership, Role
from apps.garages.services import ensure_personal_garage
from apps.records.models import Record
from apps.vehicles.models import Powertrain, Vehicle, VehicleClass
from tests.conftest import Browser

pytestmark = pytest.mark.django_db


def _vehicle(
    garage: Garage,
    name: str,
    *,
    powertrain: str = Powertrain.COMBUSTION,
    archived: bool = False,
) -> Vehicle:
    return Vehicle.objects.create(
        garage=garage,
        name=name,
        vehicle_class=VehicleClass.CAR,
        powertrain=powertrain,
        archived_at=datetime(2026, 12, 1, tzinfo=UTC) if archived else None,
    )


def _fuel_payload(
    vehicle: Vehicle, *, client_id: str | None = None, currency: str = "IDR"
) -> dict[str, object]:
    return {
        "client_id": client_id or str(uuid4()),
        "vehicle_id": str(vehicle.pk),
        "occurred_at": "2026-12-30T07:15:00Z",
        "total_amount": "250000.000",
        "currency": currency,
        "fuel": {
            "unit": "litre",
            "volume": "25.000",
            "unit_price": "10000.000",
            "grade": "Pertalite",
            "station": "SPBU Senayan",
            "fill_level": "full",
            "missed_previous": False,
            "calculated": "none",
        },
        "reading": {"entered_value": "48201.0", "entered_unit": "km"},
        "notes": "Morning fill",
    }


def test_replay_vs_independent_similar_submissions(browser: Browser, sari: User) -> None:
    garage = ensure_personal_garage(sari)
    avanza = _vehicle(garage, "Avanza")
    browser.login()
    url = f"garages/{garage.pk}/records/fuel/"

    first = _fuel_payload(avanza)
    created = browser.post(url, first)
    assert created.status_code == 201

    # Replay with the same client_id returns 200 and does not add a second record.
    replayed = browser.post(url, first)
    assert replayed.status_code == 200
    assert replayed.json()["id"] == created.json()["id"]

    # Same client_id with changed content is refused with 409 conflict.
    changed = {**first, "total_amount": "260000.000"}
    conflict = browser.post(url, changed)
    assert (conflict.status_code, conflict.json()["code"]) == (409, "conflict")

    # An independently entered similar submission (different client_id) survives on its own.
    similar = {**first, "client_id": str(uuid4())}
    second = browser.post(url, similar)
    assert second.status_code == 201
    assert second.json()["id"] != created.json()["id"]
    assert Record.objects.filter(garage=garage, deleted_at=None).count() == 2


def test_reassignment_enforces_vehicle_authorization_and_powertrain(
    browser: Browser, sari: User
) -> None:
    garage = ensure_personal_garage(sari)
    archived = _vehicle(garage, "Old Car", archived=True)
    ev = _vehicle(garage, "Ioniq 5", powertrain=Powertrain.BATTERY_ELECTRIC)
    active = _vehicle(garage, "Avanza")

    stranger = User.objects.create_user("stranger", password="not-the-same-password")
    other_garage = ensure_personal_garage(stranger)
    other_vehicle = _vehicle(other_garage, "Other Car")

    browser.login()
    url = f"garages/{garage.pk}/records/fuel/"
    client_id = str(uuid4())

    # Archived vehicle -> 409 vehicle_archived.
    refused_archived = browser.post(url, _fuel_payload(archived, client_id=client_id))
    assert (refused_archived.status_code, refused_archived.json()["code"]) == (
        409,
        "vehicle_archived",
    )

    # Incompatible powertrain -> 400 invalid naming vehicle_id.
    refused_ev = browser.post(url, _fuel_payload(ev, client_id=client_id))
    assert refused_ev.status_code == 400
    assert refused_ev.json()["code"] == "invalid"
    assert "vehicle_id" in refused_ev.json()["field_errors"]

    # Unauthorized vehicle in another garage -> 404.
    refused_other = browser.post(url, _fuel_payload(other_vehicle, client_id=client_id))
    assert refused_other.status_code == 404

    # Reassigned to an authorized active combustion vehicle with the same client_id -> 201.
    accepted = browser.post(url, _fuel_payload(active, client_id=client_id))
    assert accepted.status_code == 201
    assert accepted.json()["vehicle_id"] == str(active.pk)

    # Pending attachment uploaded against the reassigned record succeeds.
    file_id = str(uuid4())
    pdf = SimpleUploadedFile("receipt.pdf", b"%PDF-1.4\n%%EOF\n", content_type="application/pdf")
    uploaded = browser.upload(
        f"garages/{garage.pk}/attachments/{file_id}/",
        vehicle_id=str(active.pk),
        record_client_id=client_id,
        file=pdf,
    )
    assert uploaded.status_code == 200
    assert uploaded.json()["vehicle_id"] == str(active.pk)
    assert uploaded.json()["record_client_id"] == client_id


def test_viewer_refusal_and_currency_correction(browser: Browser, sari: User) -> None:
    garage = ensure_personal_garage(sari)
    avanza = _vehicle(garage, "Avanza")
    browser.login()

    # Wrong currency is refused with affected field "currency" on fuel.
    fuel_id = str(uuid4())
    bad_fuel = browser.post(
        f"garages/{garage.pk}/records/fuel/",
        _fuel_payload(avanza, client_id=fuel_id, currency="USD"),
    )
    assert bad_fuel.status_code == 400
    assert bad_fuel.json()["code"] == "invalid"
    assert "currency" in bad_fuel.json()["field_errors"]

    # Correcting the currency lets the same client_id succeed.
    fixed_fuel = browser.post(
        f"garages/{garage.pk}/records/fuel/",
        _fuel_payload(avanza, client_id=fuel_id, currency="IDR"),
    )
    assert fixed_fuel.status_code == 201

    # Demote writer to Viewer -> 403 permission_denied.
    GarageMembership.objects.filter(garage=garage, user=sari).update(role=Role.VIEWER)
    denied = browser.post(f"garages/{garage.pk}/records/fuel/", _fuel_payload(avanza))
    assert (denied.status_code, denied.json()["code"]) == (403, "permission_denied")
