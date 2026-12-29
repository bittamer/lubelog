import json
from decimal import Decimal
from pathlib import Path
from typing import Any
from uuid import uuid4

import pytest

from apps.accounts.models import User
from apps.garages.services import ensure_personal_garage
from apps.records.models import Record
from apps.vehicles.models import Vehicle

from .conftest import Browser

pytestmark = pytest.mark.django_db
CASES = json.loads((Path(__file__).parents[2] / "fixtures/calculations/fuel.json").read_text())


@pytest.fixture
def purchase(browser: Browser, sari: User) -> tuple[Browser, str, dict[str, Any]]:
    garage = ensure_personal_garage(sari)
    vehicle = Vehicle.objects.create(
        garage=garage, name="Avanza", vehicle_class="car", powertrain="combustion"
    )
    assert browser.login(sari.username).status_code == 200
    return (
        browser,
        f"garages/{garage.pk}/records/",
        dict(
            client_id=str(uuid4()),
            vehicle_id=str(vehicle.pk),
            occurred_at="2026-12-29T08:00:00Z",
            fuel={"unit": "litre"},
        ),
    )


Purchase = tuple[Browser, str, dict[str, Any]]


@pytest.mark.parametrize("example", CASES)
def test_calculation(purchase: Purchase, example: dict[str, str]) -> None:
    browser, path, data = purchase
    data["currency"] = "IDR"
    for key in ("volume", "unit_price", "total"):
        if key != example["calculated"]:
            if key == "total":
                data["total_amount"] = example[key]
            else:
                data["fuel"][key] = example[key]
    response = browser.post(path + "fuel/", data)
    assert response.status_code == 201, response.content
    saved = response.json()
    assert saved["fuel"]["calculated"] == example["calculated"]
    for key in ("volume", "unit_price", "total"):
        assert Decimal(saved["total_amount"] if key == "total" else saved["fuel"][key]) == Decimal(
            example[key]
        )


def test_retry(purchase: Purchase) -> None:
    browser, path, data = purchase
    data.update(
        total_amount="12345678901234.567",
        currency="IDR",
        reading={"entered_value": "17.5", "entered_unit": "mi"},
        notes="test",
    )
    data["fuel"].update(grade="RON 92", station="ABC", missed=True, fill="partial")
    response = browser.post(path + "fuel/", data)
    assert response.status_code == 201
    saved = response.json()
    assert saved["total_amount"] == data["total_amount"]
    assert saved["fuel"]["volume"] is None
    assert saved["reading"]["odometer_km"] == "28.2"
    assert Record.objects.get().garage.currency_locked
    assert browser.post(path + "fuel/", data).status_code == 200
    assert browser.get(path).json()["records"] == [saved]
    data["fuel"]["missed"] = False
    assert browser.post(path + "fuel/", data).status_code == 409
    assert Record.objects.count() == 1


def test_sparse(purchase: Purchase) -> None:
    browser, path, data = purchase
    for volume in (None, "0", "-1", "1.1234567", 1.1):
        data["fuel"]["volume"] = volume
        assert browser.post(path + "fuel/", data).status_code == 400
    data["fuel"].update(volume="0.012345", unit="gallon")
    saved = browser.post(path + "fuel/", data).json()
    assert saved["total_amount"] is saved["reading"] is None
    assert saved["fuel"]["fill"] == "unknown"
    assert not Record.objects.get().garage.currency_locked
    assert (
        browser.post(
            path + "readings/", dict(data, entered_value="5", entered_unit="km")
        ).status_code
        == 409
    )


def test_rejections_do_not_lock_currency(purchase: Purchase) -> None:
    browser, path, data = purchase
    vehicle = Vehicle.objects.get(pk=data["vehicle_id"])
    data.update(total_amount="45.50", currency="USD")
    assert browser.post(path + "fuel/", data).status_code == 400
    data["currency"] = "IDR"
    data["fuel"].update(volume="2", unit_price="23", calculated="total")
    assert browser.post(path + "fuel/", data).status_code == 400
    data["fuel"]["calculated"] = "none"
    vehicle.powertrain = "battery_electric"
    vehicle.save()
    assert browser.post(path + "fuel/", data).status_code == 400
    assert not vehicle.garage.currency_locked
    assert not Record.objects.exists()


def test_isolation(purchase: Purchase) -> None:
    browser, path, data = purchase
    data["fuel"]["volume"] = "1"
    stranger = User.objects.create_user("other")
    other = ensure_personal_garage(stranger)
    other_vehicle = Vehicle.objects.create(
        garage=other, name="Other", vehicle_class="car", powertrain="hybrid"
    )
    assert browser.post(f"garages/{other.pk}/records/fuel/", data).status_code == 404
    assert (
        browser.post(path + "fuel/", dict(data, vehicle_id=str(other_vehicle.pk))).status_code
        == 404
    )
    anonymous = Browser()
    anonymous.session()
    assert anonymous.post(path + "fuel/", data).status_code == 401
    assert not Record.objects.exists()


def test_explicit_receipt_wins_and_calculated_retry_is_stable(purchase: Purchase) -> None:
    browser, path, data = purchase
    data.update(currency="IDR", total_amount="99.125")
    data["fuel"].update(volume="10", unit_price="10", fill="full")
    saved = browser.post(path + "fuel/", data).json()
    assert saved["total_amount"] == "99.125"
    assert saved["fuel"]["calculated"] == "none"
    data.update(client_id=str(uuid4()), total_amount="100")
    data["fuel"]["calculated"] = "total"
    assert browser.post(path + "fuel/", data).status_code == 201
    del data["total_amount"]
    assert browser.post(path + "fuel/", data).status_code == 200
    assert Record.objects.count() == 2
