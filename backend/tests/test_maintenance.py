from decimal import Decimal
from typing import Any
from unittest.mock import patch
from uuid import uuid4

import pytest
from django.db.models import Sum

from apps.accounts.models import User
from apps.garages.models import Garage, Role
from apps.records.distance import vehicle_distance
from apps.records.models import Record
from apps.vehicles.models import Vehicle
from apps.vehicles.services import set_archived

from . import test_records as records
from .conftest import Browser
from .test_records import SignIn, reading, readings, timeline

# Reuse the record API fixtures without registering a global pytest plugin.
garage, vehicle, mine = records.garage, records.vehicle, records.mine
sign_in, budi = records.sign_in, records.budi

pytestmark = pytest.mark.django_db


def visit(vehicle: Vehicle, **changes: Any) -> dict[str, Any]:
    return {
        "client_id": str(uuid4()),
        "vehicle_id": str(vehicle.pk),
        "occurred_at": "2024-01-03T04:12:00Z",
        "description": "Oil change",
        "maintenance": {"category": "service"},
        **changes,
    }


def test_sparse_and_free(mine: Browser, garage: Garage, vehicle: Vehicle) -> None:
    url = timeline(garage) + "maintenance/"
    response = mine.post(url, visit(vehicle))
    assert response.status_code == 201
    assert response.json()["reading"] is None
    assert response.json()["total_amount"] is None
    garage.refresh_from_db()
    assert not garage.currency_locked
    response = mine.post(url, visit(vehicle, total_amount="0", currency="IDR"))
    assert response.json()["total_amount"] == "0.000"
    garage.refresh_from_db()
    assert garage.currency_locked


def test_one_visit(mine: Browser, garage: Garage, vehicle: Vehicle) -> None:
    url = timeline(garage) + "maintenance/"
    detail: dict[str, Any] = {
        "category": "repair",
        "workshop": "A",
        "tags": ["chain", "drive"],
        "items": [
            {"description": "Chain", "amount": "32.135"},
            {"description": "Fit", "amount": None},
        ],
    }
    body = visit(
        vehicle,
        maintenance=detail,
        total_amount="30.001",
        currency="IDR",
        reading={"entered_value": "12.1", "entered_unit": "mi"},
        notes="Warranty",
    )
    assert mine.post(url, body).status_code == 201
    again = mine.post(url, body)
    assert again.status_code == 200
    assert again.json()["maintenance"] == detail
    assert again.json()["reading"]["odometer_km"] == "19.5"
    assert mine.get(timeline(garage)).json()["records"] == [again.json()]
    assert len(vehicle_distance(vehicle).readings) == 1
    assert Record.objects.aggregate(cost=Sum("total_amount"))["cost"] == Decimal("30.001")
    detail["items"].reverse()
    assert mine.post(url, body).status_code == 409
    assert (
        mine.post(readings(garage), reading(vehicle, client_id=body["client_id"])).status_code
        == 409
    )


def test_item_only(mine: Browser, garage: Garage, vehicle: Vehicle) -> None:
    body = visit(
        vehicle,
        maintenance={"category": "upgrade", "items": [{"description": "Rack", "amount": "25"}]},
        currency="IDR",
    )
    response = mine.post(timeline(garage) + "maintenance/", body)
    assert response.status_code == 201
    assert response.json()["total_amount"] is None
    garage.refresh_from_db()
    assert garage.currency_locked


@pytest.mark.parametrize(
    "invalid",
    [
        {"description": " "},
        {"maintenance": {"category": "wash"}},
        {"total_amount": "1"},
        {"total_amount": "0.0001", "currency": "IDR"},
        {"total_amount": 1, "currency": "IDR"},
        {"maintenance": {"category": "upgrade", "items": [{"description": " ", "amount": "3"}]}},
        {"reading": {"entered_unit": "km"}},
        {"reading": {"entered_unit": "km", "entered_value": 1.5}},
        {"currency": "USD", "total_amount": "10"},
    ],
)
def test_invalid(mine: Browser, garage: Garage, vehicle: Vehicle, invalid: dict[str, Any]) -> None:
    assert (
        mine.post(timeline(garage) + "maintenance/", visit(vehicle, **invalid)).status_code == 400
    )
    assert not Record.objects.exists()
    garage.refresh_from_db()
    assert not garage.currency_locked


def test_private(
    garage: Garage, vehicle: Vehicle, budi: User, sign_in: SignIn, browser: Browser
) -> None:
    url = timeline(garage) + "maintenance/"
    other = sign_in(budi)
    browser.session()
    assert browser.post(url, visit(vehicle)).status_code == 401
    assert other.post(url, visit(vehicle)).status_code == 404
    garage.memberships.create(user=budi, role=Role.VIEWER)
    assert other.post(url, visit(vehicle)).status_code == 403
    assert not Record.objects.exists()


def test_retry_after_archive(mine: Browser, garage: Garage, vehicle: Vehicle, sari: User) -> None:
    url = timeline(garage) + "maintenance/"
    body = visit(vehicle)
    saved = mine.post(url, body)
    set_archived(vehicle, actor=sari, archived=True)
    assert mine.post(url, body).json() == saved.json()
    assert mine.post(url, visit(vehicle)).status_code == 409
    assert Record.objects.count() == 1


def test_failed_detail_rolls_back_amount_and_currency(
    mine: Browser, garage: Garage, vehicle: Vehicle
) -> None:
    body = visit(
        vehicle,
        total_amount="100",
        currency="IDR",
        reading={"entered_unit": "km", "entered_value": "150"},
    )
    with (
        patch(
            "apps.records.maintenance.ReadingDetail.objects.create",
            side_effect=RuntimeError("stop"),
        ),
        pytest.raises(RuntimeError, match="stop"),
    ):
        mine.post(timeline(garage) + "maintenance/", body)
    garage.refresh_from_db()
    assert not garage.currency_locked
    assert not Record.objects.exists()


def test_invalid_item_identifies_its_position(
    mine: Browser, garage: Garage, vehicle: Vehicle
) -> None:
    body = visit(
        vehicle,
        maintenance={
            "category": "service",
            "items": [{"description": "Oil"}, {"description": "Filter", "amount": "-2"}],
        },
    )
    response = mine.post(timeline(garage) + "maintenance/", body)
    assert response.status_code == 400
    fields = response.json()["field_errors"]
    assert list(fields) == ["maintenance.items.1.amount"]
    assert isinstance(fields["maintenance.items.1.amount"][0], str)
