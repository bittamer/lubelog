import json
from collections.abc import Callable
from pathlib import Path
from typing import Any
from uuid import uuid4

import pytest
from django.utils import timezone

from apps.accounts.models import User
from apps.garages.models import Role
from apps.garages.services import ensure_personal_garage
from apps.records.models import Record
from apps.vehicles.models import Vehicle

from .conftest import PASSWORD, Browser

pytestmark = pytest.mark.django_db


@pytest.fixture
def session(sari: User, new_browser: Callable[[], Browser]) -> tuple[Browser, str, dict[str, Any]]:
    garage = ensure_personal_garage(sari)
    car = Vehicle.objects.create(
        garage=garage, name="EV", vehicle_class="car", powertrain="battery_electric"
    )
    browser = new_browser()
    assert browser.login(sari.username).status_code == 200
    return (
        browser,
        f"garages/{garage.pk}/records/",
        {
            "client_id": str(uuid4()),
            "vehicle_id": str(car.pk),
            "occurred_at": "2026-12-28T01:00:00Z",
            "charging": {"location": "home", "energy_kwh": "18.5"},
        },
    )


Session = tuple[Browser, str, dict[str, Any]]


def test_paid_phev_with_power_and_reading(session: Session) -> None:
    browser, path, body = session
    Vehicle.objects.update(powertrain="plug_in_hybrid")
    body["charging"].update(
        power_kw="7.4",
        tariff_per_kwh="1500",
        battery_start=0,
        battery_end=100,
        duration_minutes=150,
        current="ac",
    )
    body.update(currency="IDR", reading={"entered_value": "10", "entered_unit": "mi"})
    url = path + "charging/"
    first = browser.post(url, body)
    assert first.status_code == 201
    saved = first.json()
    assert saved["charging"] == {
        "location": "home",
        "current": "ac",
        "power_kw": "7.400",
        "energy_kwh": "18.500",
        "tariff_per_kwh": "1500.000000",
        "battery_start": 0,
        "battery_end": 100,
        "duration_minutes": 150,
    }
    assert saved["total_amount"] == "27750.000"
    assert saved["reading"]["odometer_km"] == "16.1"
    assert browser.get(path).json()["records"] == [saved]
    assert browser.post(url, body).status_code == 200
    body["charging"]["power_kw"] = "7.401"
    assert browser.post(url, body).status_code == 409
    assert Record.objects.get().garage.currency_locked


@pytest.mark.parametrize("location", ["workplace", "public", "other"])
def test_free_without_power(session: Session, location: str) -> None:
    browser, path, body = session
    body.update(charging={"location": location}, total_amount="0", currency="IDR")
    saved = browser.post(path + "charging/", body).json()
    assert saved["charging"]["power_kw"] is None
    assert saved["charging"]["energy_kwh"] is None
    assert saved["total_amount"] == "0.000"
    assert saved["reading"] is None
    assert browser.get(path).json()["records"] == [saved]
    assert Record.objects.get().garage.currency_locked


def test_energy_only(session: Session) -> None:
    browser, path, body = session
    saved = browser.post(path + "charging/", body).json()
    assert saved["total_amount"] is None
    assert not Record.objects.get().garage.currency_locked


@pytest.mark.parametrize(
    "change",
    [
        {"energy_kwh": None, "power_kw": "10"},
        {"power_kw": "0"},
        {"battery_end": 101},
        {"duration_minutes": 0},
        {"energy_kwh": "-1"},
        {"current": "maybe"},
    ],
)
def test_invalid(session: Session, change: dict[str, Any]) -> None:
    browser, path, body = session
    body["charging"].update(change)
    assert browser.post(path + "charging/", body).status_code == 400
    assert not Record.objects.exists()


def test_refusals(session: Session, new_browser: Callable[[], Browser]) -> None:
    browser, path, body = session
    url = path + "charging/"
    anonymous = new_browser()
    anonymous.session()
    assert anonymous.post(url, body).status_code == 401
    assert browser.post(url, {**body, "vehicle_id": str(uuid4())}).status_code == 404
    assert browser.post(url, {**body, "currency": "USD", "total_amount": "10"}).status_code == 400
    Vehicle.objects.update(powertrain="hybrid")
    assert browser.post(url, body).status_code == 400
    assert not Record.objects.exists()


def test_garage_isolation_and_viewer(session: Session, new_browser: Callable[[], Browser]) -> None:
    _, path, body = session
    user = User.objects.create_user("viewer", PASSWORD)
    browser = new_browser()
    assert browser.login(user.username).status_code == 200
    assert browser.post(path + "charging/", body).status_code == 404
    Vehicle.objects.get().garage.memberships.create(user=user, role=Role.VIEWER)
    assert browser.post(path + "charging/", body).status_code == 403
    assert not Record.objects.exists()


@pytest.mark.parametrize(
    "example",
    json.loads(
        (Path(__file__).parents[2] / "fixtures" / "calculations" / "charging.json").read_text()
    ),
)
def test_tariff_rounding(session: Session, example: dict[str, str]) -> None:
    browser, path, body = session
    body["charging"].update(energy_kwh=example["energy"], tariff_per_kwh=example["tariff"])
    body["currency"] = "IDR"
    assert browser.post(path + "charging/", body).json()["total_amount"] == example["total"]


def test_known_total_overrides_tariff_and_replay_after_archive(session: Session) -> None:
    browser, path, body = session
    body["charging"].update(tariff_per_kwh="1.5")
    body.update(currency="IDR", total_amount="0")
    url = path + "charging/"
    saved = browser.post(url, body).json()
    assert saved["total_amount"] == "0.000"
    Vehicle.objects.update(archived_at=timezone.now())
    assert browser.post(url, body).json() == saved
    assert browser.post(url, {**body, "client_id": str(uuid4())}).status_code == 409
    assert Record.objects.count() == 1


def test_a_charging_id_cannot_be_reused_for_a_standalone_reading(session: Session) -> None:
    browser, path, body = session
    url = path + "charging/"
    assert browser.post(url, body).status_code == 201
    reading = {**body, "entered_unit": "km", "entered_value": "100"}
    del reading["charging"]
    assert browser.post(path + "readings/", reading).status_code == 409
    assert browser.post(url, {**body, "reading": reading}).status_code == 409
    assert Record.objects.count() == 1


def test_invalid_reading_leaves_no_cost_or_currency_lock(session: Session) -> None:
    browser, path, body = session
    body.update(
        total_amount="12", currency="IDR", reading={"entered_unit": "km", "entered_value": "-1"}
    )
    assert browser.post(path + "charging/", body).status_code == 400
    assert not Record.objects.exists()
    assert not Vehicle.objects.get().garage.currency_locked
