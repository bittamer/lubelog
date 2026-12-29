from decimal import Decimal
from typing import Any
from uuid import uuid4

import pytest
from django.db.models import Sum

from apps.accounts.models import User
from apps.garages.models import Garage, Role
from apps.garages.services import CurrencyLocked, ensure_personal_garage, update_garage
from apps.records.distance import vehicle_distance
from apps.records.expenses import NewExpenseSerializer, create_expense
from apps.records.models import ExpenseDetail, Record
from apps.vehicles.models import Vehicle

from .conftest import PASSWORD, Browser
from .test_records import at_once

pytestmark = pytest.mark.django_db
Payment = tuple[Garage, Vehicle, str, dict[str, Any]]


@pytest.fixture
def payment(sari: User, browser: Browser) -> Payment:
    garage = ensure_personal_garage(sari)
    assert browser.login(sari.username).status_code == 200
    vehicle = Vehicle.objects.create(
        garage=garage, name="Vario", vehicle_class="motorcycle", powertrain="combustion"
    )
    return (
        garage,
        vehicle,
        f"garages/{garage.pk}/records/expenses/",
        {
            "vehicle_id": str(vehicle.pk),
            "client_id": str(uuid4()),
            "occurred_at": "2026-10-10T01:00:00Z",
            "expense": {"category": "parking"},
            "total_amount": "5000",
            "currency": "IDR",
        },
    )


def test_payment_once(browser: Browser, payment: Payment, sari: User) -> None:
    garage, vehicle, url, data = payment
    response = browser.post(url, data)
    assert response.status_code == 201
    saved = response.json()
    assert saved["reading"] is None
    assert saved["expense"] == {"category": "parking", "label": ""}
    assert saved["record_type"] == "expense"
    assert saved["total_amount"] == "5000.000"
    assert browser.post(url, data).json() == saved
    assert browser.get(f"garages/{garage.pk}/records/").json()["records"] == [saved]
    for change in (
        {"expense": {"category": "tolls"}},
        {"total_amount": "5010"},
        {"reading": {"entered_value": "1", "entered_unit": "km"}},
    ):
        assert browser.post(url, data | change).status_code == 409
    assert vehicle.records.aggregate(total=Sum("total_amount"))["total"] == Decimal(5000)
    with pytest.raises(CurrencyLocked):
        update_garage(garage, actor=sari, currency="USD")


def test_exact_and_one_reading(browser: Browser, payment: Payment, sari: User) -> None:
    garage, vehicle, url, data = payment
    update_garage(garage, actor=sari, currency="KWD")
    data.update(
        currency="KWD",
        total_amount="99999999999999.123",
        expense={"category": "other", "label": "Ferry"},
        reading={"entered_value": "123.5", "entered_unit": "mi"},
    )
    saved = browser.post(url, data).json()
    assert saved["total_amount"] == data["total_amount"]
    assert saved["expense"] == data["expense"]
    assert saved["reading"]["entered_value"] == "123.5"
    assert browser.post(url, data).status_code == 200
    assert len(vehicle_distance(vehicle).readings) == vehicle.records.count() == 1


@pytest.mark.parametrize(
    "change",
    [
        {"expense": {"category": "fuel"}},
        {"expense": None},
        {"total_amount": None},
        {"total_amount": 0.123},
        {"total_amount": "-1"},
        {"total_amount": "1e3"},
        {"reading": {"entered_value": 12.5, "entered_unit": "km"}},
        {"total_amount": "1.0001"},
        {"currency": "USD"},
        {"reading": {"entered_value": "-1", "entered_unit": "km"}},
    ],
)
def test_invalid_does_not_lock(browser: Browser, payment: Payment, change: dict[str, Any]) -> None:
    garage, _, url, data = payment
    response = browser.post(url, data | change)
    if "currency" in change:
        assert response.status_code == 409
        assert response.json()["code"] == "currency_mismatch"
    else:
        assert response.status_code == 400
        fields = response.json()["field_errors"]
        assert fields and all(isinstance(messages, list) for messages in fields.values())
    garage.refresh_from_db()
    assert not garage.currency_locked
    assert not Record.objects.exists()


def test_access_and_vehicle_scope(browser: Browser, payment: Payment, sari: User) -> None:
    garage, _, url, data = payment
    other = ensure_personal_garage(User.objects.create_user("second", PASSWORD))
    outside = Vehicle.objects.create(
        garage=other, name="XSR", vehicle_class="motorcycle", powertrain="combustion"
    )
    assert browser.post(url, data | {"vehicle_id": str(outside.pk)}).status_code == 404
    assert browser.post(f"garages/{other.pk}/records/expenses/", data).status_code == 404
    garage.memberships.filter(user=sari).update(role=Role.VIEWER)
    assert browser.post(url, data).status_code == 403
    unsigned = Browser()
    unsigned.session()
    assert unsigned.post(url, data).status_code == 401
    assert not Record.objects.exists()


def test_detail_failure_rolls_back_currency_and_record(
    payment: Payment, sari: User, monkeypatch: pytest.MonkeyPatch
) -> None:
    garage, _, _, data = payment
    request = NewExpenseSerializer(data=data)
    request.is_valid(raise_exception=True)

    def fail(**kwargs: Any) -> None:
        raise RuntimeError

    monkeypatch.setattr(ExpenseDetail.objects, "create", fail)
    with pytest.raises(RuntimeError):
        create_expense(garage, actor=sari, **request.validated_data)
    garage.refresh_from_db()
    assert not garage.currency_locked
    assert not garage.records.exists()


@pytest.mark.django_db(transaction=True)
def test_parallel_retries(payment: Payment, sari: User) -> None:
    garage, _, _, data = payment
    request = NewExpenseSerializer(data=data)
    request.is_valid(raise_exception=True)
    results = at_once([lambda: create_expense(garage, actor=sari, **request.validated_data)] * 4)
    assert sorted(created for _, created in results) == [False, False, False, True]
    assert garage.records.aggregate(total=Sum("total_amount"))["total"] == Decimal(5000)
    assert ExpenseDetail.objects.count() == 1
