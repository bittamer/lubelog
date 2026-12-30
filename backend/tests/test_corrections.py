from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from typing import Any
from uuid import uuid4

import pytest
from django.db import connection

from apps.accounts.models import User
from apps.garages.models import Role
from apps.garages.services import ensure_personal_garage
from apps.records.models import Record
from apps.vehicles.services import set_archived

from .conftest import PASSWORD, Browser
from .test_attachments import content, upload
from .test_records import add_vehicle, reading, readings, timeline

pytestmark = pytest.mark.django_db


def replace(browser: Browser, path: str, body: dict[str, Any]) -> Any:
    return browser.http.put(
        f"/api/v1/{path}",
        data=body,
        content_type="application/json",
        headers={"X-CSRFToken": browser.token},
    )


def test_change_and_remove(browser: Browser, sari: User) -> None:
    garage = ensure_personal_garage(sari)
    vehicle = add_vehicle(garage, "XSR")
    browser.login()
    body = reading(vehicle)
    saved = browser.post(readings(garage), body).json()
    path = f"{timeline(garage)}{saved['id']}/"
    changes = f"garages/{garage.pk}/changes/"
    cursor = browser.get(changes).json()["cursor"]
    body.update(entered_value="25", entered_unit="mi")
    edit = {"reading": body}
    assert replace(browser, path, edit).status_code == 400
    assert browser.delete(path).status_code == 400
    other = User.objects.create_user("other", PASSWORD)
    viewer = Browser()
    viewer.login("other")
    current = path + "?version=1"
    assert replace(viewer, current, edit).status_code == 404
    assert viewer.delete(current).status_code == 404
    garage.memberships.create(user=other, role=Role.VIEWER)
    assert replace(viewer, current, edit).status_code == 403
    assert viewer.delete(current).status_code == 403
    garage.memberships.filter(user=other).update(role=Role.MEMBER)
    updated = replace(viewer, current, edit).json()
    assert updated["version"] == 2 and updated["author_id"] == saved["author_id"]
    assert updated["reading"]["odometer_km"] == "40.2"
    assert browser.get(f"{changes}?cursor={cursor}").json()["records"] == [updated]
    assert browser.delete(current).status_code == 409
    assert browser.delete(path + "?version=2").status_code == 204
    garage.memberships.filter(user=other).update(role=Role.VIEWER)
    assert viewer.delete(path + "?version=2").status_code == 403
    assert browser.get(f"{changes}?cursor={cursor}").json()["removed_records"] == [
        body["client_id"]
    ]
    assert browser.get(timeline(garage)).json()["records"] == []
    assert browser.post(readings(garage), body).status_code == 409
    assert replace(browser, path + "?version=3", edit).status_code == 404


@pytest.mark.django_db(transaction=True)
def test_two_editors(browser: Browser, sari: User) -> None:
    garage = ensure_personal_garage(sari)
    vehicle = add_vehicle(garage, "XSR")
    browser.login()
    body = reading(vehicle)
    saved = browser.post(readings(garage), body).json()
    path = f"{timeline(garage)}{saved['id']}/?version=1"
    ready = Barrier(2)

    def edit(value: str) -> int:
        try:
            device = Browser()
            device.login()
            ready.wait(5)
            response = replace(device, path, {"reading": dict(body, entered_value=value)})
            return int(response.status_code)
        finally:
            connection.close()

    with ThreadPoolExecutor(2) as workers:
        assert sorted(workers.map(edit, ("100", "300"))) == [200, 409]
    assert Record.objects.get().version == 2


@pytest.mark.parametrize(
    ("kind", "path", "detail"),
    [
        ("expense", "expenses", {"category": "parking"}),
        (
            "maintenance",
            "maintenance",
            {"category": "repair", "items": [{"description": "Tire", "amount": "20"}]},
        ),
        ("charging", "charging", {"location": "home", "power_kw": "7"}),
        ("fuel", "fuel", {"unit": "litre", "volume": "2"}),
    ],
)
def test_one_total_and_reading(
    browser: Browser, sari: User, kind: str, path: str, detail: dict[str, Any]
) -> None:
    garage = ensure_personal_garage(sari)
    vehicle = add_vehicle(garage, "Car")
    if kind == "charging":
        vehicle.powertrain = "battery_electric"
        vehicle.save()
    browser.login()
    body = reading(vehicle)
    body["reading"] = {key: body.pop(key) for key in ("entered_value", "entered_unit")}
    body.update(total_amount="20", currency=garage.currency)
    body[kind] = detail
    if kind == "maintenance":
        body["description"] = "Repair"
    saved = browser.post(f"{timeline(garage)}{path}/", body).json()
    url = f"{timeline(garage)}{saved['id']}/"
    body.update(total_amount="30", reading={"entered_value": "22", "entered_unit": "km"})
    if kind == "maintenance":
        detail["items"] = [{"description": "Labor", "amount": "24"}]
    if kind == "charging":
        detail.pop("power_kw")
    edit = {kind: body}
    assert (
        replace(browser, url + "?version=1", {kind: dict(body, currency="USD")}).status_code == 409
    )
    response = replace(browser, url + "?version=1", edit)
    assert response.status_code == 200
    assert replace(browser, url + "?version=1", edit).status_code == 409
    [record] = browser.get(timeline(garage)).json()["records"]
    assert record == response.json()
    assert record["total_amount"] == "30.000" and record["reading"]["odometer_km"] == "22.0"
    if kind == "maintenance":
        assert record[kind]["items"] == [{"description": "Labor", "amount": "24.000"}]
    if kind == "charging":
        assert record[kind]["power_kw"] is None
    body.pop("reading")
    assert replace(browser, url + "?version=2", edit).json()["reading"] is None
    assert browser.delete(url + "?version=3").status_code == 204
    assert browser.post(f"{timeline(garage)}{path}/", body).status_code == 409


def test_receipt_survives_edit_then_leaves_with_record(browser: Browser, sari: User) -> None:
    garage = ensure_personal_garage(sari)
    vehicle = add_vehicle(garage, "XSR")
    browser.login()
    body = reading(vehicle)
    saved = browser.post(readings(garage), body).json()
    path = f"{timeline(garage)}{saved['id']}/"
    receipt = uuid4()
    assert upload(browser, vehicle, receipt, record_client_id=body["client_id"]).status_code == 200
    body["notes"] = "Updated"
    assert replace(browser, path + "?version=1", {"reading": body}).status_code == 200
    assert content(browser, garage, receipt).status_code == 200
    changes = f"garages/{garage.pk}/changes/"
    cursor = browser.get(changes).json()["cursor"]
    assert browser.delete(path + "?version=2").status_code == 204
    # The first reply was lost. Only that exact deletion can be confirmed again.
    assert browser.delete(path + "?version=2").status_code == 204
    assert browser.delete(path + "?version=1").status_code == 404
    assert browser.post(readings(garage), body).status_code == 409
    assert upload(browser, vehicle, receipt, record_client_id=body["client_id"]).status_code == 410
    assert upload(browser, vehicle, uuid4(), record_client_id=body["client_id"]).status_code == 404
    assert content(browser, garage, receipt).status_code == 404
    page = browser.get(f"{changes}?cursor={cursor}").json()
    assert page["files"]["removed"] == [str(receipt)]
    assert page["removed_records"] == [body["client_id"]]


def test_identity_and_archive_guard(browser: Browser, sari: User) -> None:
    garage = ensure_personal_garage(sari)
    vehicle = add_vehicle(garage, "XSR")
    browser.login()
    body = reading(vehicle)
    saved = browser.post(readings(garage), body).json()
    url = f"{timeline(garage)}{saved['id']}/?version=1"
    for changed in (
        dict(body, client_id=str(uuid4())),
        dict(body, vehicle_id=str(add_vehicle(garage, "Other").pk)),
        dict(body, entered_value="-10"),
    ):
        assert replace(browser, url, {"reading": changed}).status_code == 400
    assert replace(browser, url, {}).status_code == 400
    assert browser.get(timeline(garage)).json()["records"] == [saved]
    set_archived(vehicle, actor=sari, archived=True)
    assert replace(browser, url, {"reading": body}).status_code == 409
    assert browser.delete(url).status_code == 409
    assert browser.get(timeline(garage)).json()["records"] == [saved]


@pytest.mark.django_db(transaction=True)
def test_undo_racing_receipt(browser: Browser, sari: User) -> None:
    garage = ensure_personal_garage(sari)
    vehicle = add_vehicle(garage, "XSR")
    browser.login()
    body = reading(vehicle)
    saved = browser.post(readings(garage), body).json()
    path = f"{timeline(garage)}{saved['id']}/?version=1"
    receipt = uuid4()
    ready = Barrier(2)

    def send() -> int:
        try:
            device = Browser()
            device.login()
            ready.wait(5)
            response = upload(device, vehicle, receipt, record_client_id=body["client_id"])
            return int(response.status_code)
        finally:
            connection.close()

    with ThreadPoolExecutor(1) as workers:
        reply = workers.submit(send)
        ready.wait(5)
        assert browser.delete(path).status_code == 204
        assert reply.result() in (200, 404)
    assert content(browser, garage, receipt).status_code == 404
    assert browser.post(readings(garage), body).status_code == 409
    retry = upload(browser, vehicle, receipt, record_client_id=body["client_id"])
    assert retry.status_code in (404, 410)
    assert browser.get(timeline(garage)).json()["records"] == []
