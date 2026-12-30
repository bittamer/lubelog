from concurrent.futures import ThreadPoolExecutor
from threading import Event
from uuid import uuid4

import pytest
from django.db import connection, transaction
from django.db.migrations.executor import MigrationExecutor
from django.utils import timezone

from apps.accounts.models import User
from apps.attachments.services import remove_attachment
from apps.garages.services import ensure_personal_garage
from apps.records.models import Record
from apps.vehicles.services import set_archived

from .conftest import PASSWORD, Browser
from .test_attachments import path, upload
from .test_records import add_vehicle, reading, readings

pytestmark = pytest.mark.django_db


def test_pages_replay_deletions_and_restore(browser: Browser, sari: User) -> None:
    garage = ensure_personal_garage(sari)
    vehicle = add_vehicle(garage, "XSR")
    url = f"garages/{garage.pk}/changes/"
    assert browser.get(url).status_code == 401
    assert browser.login().status_code == 200
    first = browser.get(url).json()["cursor"]
    a, b = reading(vehicle), reading(vehicle)
    for body in (a, b):
        assert browser.post(readings(garage), body).status_code == 201
    page = f"{url}?cursor={first}&limit=1"
    one = browser.get(page).json()
    assert one["more"] and one == browser.get(page).json()
    assert one["records"] == [browser.post(readings(garage), a).json()]
    two = browser.get(f"{url}?cursor={one['cursor']}").json()
    assert not two["more"] and two["records"][0]["client_id"] == b["client_id"]
    Record.objects.filter(client_id=a["client_id"]).update(deleted_at=timezone.now())
    Record.objects.filter(client_id=b["client_id"]).delete()
    file = uuid4()
    remove_attachment(garage, actor=sari, client_id=file)
    gone = browser.get(f"{url}?cursor={two['cursor']}").json()
    assert set(gone["removed_records"]) == {a["client_id"], b["client_id"]}
    assert gone["files"]["removed"] == [str(file)]
    assert browser.get(f"{url}?cursor={gone['cursor']}").json()["cursor"] == gone["cursor"]
    assert browser.get(f"{url}?limit=0").status_code == 400
    assert browser.get(f"{url}?cursor={uuid4()}").status_code == 410
    assert browser.post(readings(garage), reading(vehicle)).status_code == 201
    set_archived(vehicle, actor=sari, archived=True)
    archived = browser.get(url).json()
    assert archived["records"] == []
    set_archived(vehicle, actor=sari, archived=False)
    assert len(browser.get(f"{url}?cursor={archived['cursor']}").json()["records"]) == 1


def test_access_and_cursor_belong_to_one_garage(browser: Browser, sari: User) -> None:
    garage = ensure_personal_garage(sari)
    other = ensure_personal_garage(User.objects.create_user("budi", PASSWORD))
    add_vehicle(other, "Vario")
    browser.login("budi")
    url = f"garages/{other.pk}/changes/"
    cursor = browser.get(url).json()["cursor"]
    mine = Browser()
    mine.login()
    assert mine.get(url).status_code == 404
    assert mine.get(f"garages/{garage.pk}/changes/?cursor={cursor}").status_code == 410


@pytest.mark.django_db(transaction=True)
def test_later_writer_cannot_publish_past_an_uncommitted_change(sari: User) -> None:
    garage = ensure_personal_garage(sari)
    started = Event()

    def second() -> None:
        try:
            started.set()
            add_vehicle(garage, "Second")
        finally:
            connection.close()

    browser = Browser()
    browser.login()
    url = f"garages/{garage.pk}/changes/"
    with ThreadPoolExecutor(1) as workers:
        with transaction.atomic():
            add_vehicle(garage, "First")
            future = workers.submit(second)
            assert started.wait(5)
            with pytest.raises(TimeoutError):
                future.result(timeout=0.25)
        future.result(timeout=5)
    first = browser.get(f"{url}?limit=1").json()
    assert first["more"]
    assert browser.get(f"{url}?cursor={first['cursor']}").json()["vehicles_changed"]


def test_two_devices_receive_only_committed_files_and_tombstones(
    browser: Browser, sari: User
) -> None:
    garage = ensure_personal_garage(sari)
    vehicle = add_vehicle(garage, "XSR")
    url = f"garages/{garage.pk}/changes/"
    browser.login()
    second = Browser()
    second.login()
    start = second.get(url).json()["cursor"]
    with transaction.atomic():
        remove_attachment(garage, actor=sari, client_id=uuid4())
        transaction.set_rollback(True)
    assert second.get(f"{url}?cursor={start}").json()["cursor"] == start
    body = reading(vehicle)
    browser.post(readings(garage), body)
    file_id = uuid4()
    sent = upload(browser, vehicle, file_id, record_client_id=body["client_id"])
    assert sent.status_code == 200
    received = second.get(f"{url}?cursor={start}").json()
    assert received["files"] == {"attachments": [sent.json()], "removed": []}
    record = Record.objects.filter(client_id=body["client_id"])
    record.update(deleted_at=timezone.now())
    hidden = second.get(f"{url}?cursor={received['cursor']}").json()
    assert hidden["files"] == {"attachments": [], "removed": [str(file_id)]}
    record.update(deleted_at=None)
    received = second.get(f"{url}?cursor={hidden['cursor']}").json()
    assert received["files"]["attachments"] == [sent.json()]
    assert browser.delete(path(garage, file_id)).status_code == 204
    deleted = second.get(f"{url}?cursor={received['cursor']}").json()
    assert deleted["files"] == {"attachments": [], "removed": [str(file_id)]}
    assert deleted["records"] == []
    assert second.get(f"{url}?cursor={start}").json()["files"] == deleted["files"]


@pytest.mark.django_db(transaction=True)
def test_migration_seeds_existing_history_and_removed_files(browser: Browser, sari: User) -> None:
    garage = ensure_personal_garage(sari)
    vehicle = add_vehicle(garage, "Vario")
    browser.login()
    executor = MigrationExecutor(connection)
    executor.migrate([("sync", None)])
    try:
        body = reading(vehicle)
        assert browser.post(readings(garage), body).status_code == 201
        file_id = uuid4()
        remove_attachment(garage, actor=sari, client_id=file_id)
    finally:
        MigrationExecutor(connection).migrate([("sync", "0002_reminders")])
    page = browser.get(f"garages/{garage.pk}/changes/").json()
    assert page["records"][0]["client_id"] == body["client_id"]
    assert page["files"]["removed"] == [str(file_id)]


def test_mixed_page_preserves_optional_readings_and_item_prices(
    browser: Browser, sari: User
) -> None:
    garage = ensure_personal_garage(sari)
    vehicle = add_vehicle(garage, "Vario")
    browser.login()
    root = f"garages/{garage.pk}/"
    cursor = browser.get(root + "changes/").json()["cursor"]
    common = {
        "vehicle_id": str(vehicle.pk),
        "currency": garage.currency,
        "occurred_at": "2026-12-12T10:00:00Z",
    }
    visit = {
        **common,
        "client_id": str(uuid4()),
        "description": "Service",
        "maintenance": {"category": "service", "items": [{"description": "Oil", "amount": "75"}]},
    }
    payment = {
        **common,
        "client_id": str(uuid4()),
        "expense": {"category": "parking"},
        "total_amount": "10",
        "reading": {"entered_value": "123", "entered_unit": "km"},
    }
    for route, data in [("maintenance", visit), ("expenses", payment)]:
        url = root + "records/" + route + "/"
        assert browser.post(url, data).status_code == 201
        assert browser.post(url, data).status_code == 200
    first, second = browser.get(root + f"changes/?cursor={cursor}").json()["records"]
    assert first["maintenance"]["items"][0]["amount"] == "75.000"
    assert first["total_amount"] is None and first["reading"] is None
    assert second["expense"]["category"] == "parking"
    assert second["total_amount"] == "10.000"
    assert second["reading"]["entered_value"] == "123.0"
