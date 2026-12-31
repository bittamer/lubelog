"""Every address that names a garage, found through the URL map so that a new one is tested too."""

from collections.abc import Callable, Iterator
from typing import Any
from uuid import uuid4

import pytest
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import connection
from django.test.client import BOUNDARY, MULTIPART_CONTENT, encode_multipart
from django.urls import URLPattern, URLResolver, get_resolver

from apps.accounts.models import User
from apps.attachments.models import Attachment
from apps.care.models import Reminder
from apps.garages.models import Garage
from apps.garages.services import ensure_personal_garage
from apps.records.models import Record
from apps.vehicles.models import Vehicle

from .conftest import PASSWORD, Browser
from .test_attachments import upload
from .test_care import care
from .test_records import add_vehicle, reading, readings
from .test_schedules import schedule

pytestmark = pytest.mark.django_db
JSON, FORM = "application/json", encode_multipart(BOUNDARY, {})
METHODS = ("get", "post", "put", "patch", "delete")
# The printable page belongs to the browser and leads a visitor to sign-in.
PRINT = "print/garages/<uuid:garage_id>/history/"


def routes(patterns: list[Any], prefix: str = "") -> Iterator[tuple[str, Any]]:
    for entry in patterns:
        route = prefix + str(entry.pattern)
        if isinstance(entry, URLResolver):
            yield from routes(entry.url_patterns, route)
        elif isinstance(entry, URLPattern) and "garage_id" in route:
            yield route, entry.callback


ROUTES = dict(routes(get_resolver().url_patterns))


def snapshot(garage: Garage) -> list[Any]:
    """What the garage holds, and how often anything in it was written."""
    with connection.cursor() as cursor:
        cursor.execute("SELECT count(*) FROM sync_change WHERE garage_id = %s", [garage.pk])
        written = cursor.fetchone()
    return [
        written,
        Garage.objects.filter(pk=garage.pk).values().get(),
        *(
            list(model.objects.filter(garage=garage).order_by("pk").values())
            for model in (Vehicle, Record, Reminder, Attachment)
        ),
    ]


@pytest.fixture
def garage(sari: User) -> Garage:
    return ensure_personal_garage(sari)


@pytest.fixture
def ask(garage: Garage, sari: User) -> Callable[[Browser], Iterator[tuple[str, str, Any]]]:
    """Call every garage address with real IDs of Sari's, and with each method."""
    vehicle = add_vehicle(garage, "XSR 155")
    mine = Browser()
    mine.login()
    body = reading(vehicle)
    record = mine.post(readings(garage), body).json()
    reminder = mine.post(care(garage), schedule(vehicle)).json()
    file = uuid4()
    assert upload(mine, vehicle, file, record_client_id=body["client_id"]).status_code == 200
    known = {
        "garage_id": garage.pk,
        "vehicle_id": vehicle.pk,
        "record_id": record["id"],
        "reminder_id": reminder["id"],
        "client_id": file,
    }

    def call(browser: Browser) -> Iterator[tuple[str, str, Any]]:
        for route in ROUTES:
            address = "/" + route
            for name, value in known.items():
                address = address.replace(f"<uuid:{name}>", str(value))
            assert "<" not in address, f"{route} needs an ID this test does not know"
            for method in METHODS:
                for kind, sent in ((JSON, b"{}"), (MULTIPART_CONTENT, FORM)):
                    answer = browser.http.generic(
                        method.upper(),
                        f"{address}?version=1",
                        sent,
                        kind,
                        headers={"X-CSRFToken": browser.token},
                    )
                    if answer.status_code != 415:  # Uploads take no JSON.
                        break
                yield route, method, answer

    return call


def test_the_walk_finds_the_garage_addresses() -> None:
    assert PRINT in ROUTES
    assert len(ROUTES) >= 31
    for part in ("vehicles", "records", "reminders", "attachments", "analytics", "exports"):
        assert any(f"/{part}/" in route for route in ROUTES), part


@pytest.mark.parametrize("administrator", [False, True])
def test_nobody_else_learns_or_changes_anything(
    garage: Garage, ask: Callable[..., Any], administrator: bool
) -> None:
    """An installation administrator is a stranger to every garage but their own."""
    create = User.objects.create_superuser if administrator else User.objects.create_user
    create("budi", PASSWORD)
    browser = Browser()
    assert browser.login("budi").status_code == 200
    unknown = browser.get(f"garages/{uuid4()}/").json()
    before, reached = snapshot(garage), set()
    for route, method, answer in ask(browser):
        assert answer.status_code in {404, 405}, (route, method, answer.status_code)
        if answer.status_code == 404:
            reached.add(route)
            if route != PRINT:
                assert answer.json() == unknown, (route, method)
        assert b"XSR" not in answer.content
    assert reached == set(ROUTES)
    assert snapshot(garage) == before


def test_a_visitor_is_asked_to_sign_in(garage: Garage, ask: Callable[..., Any]) -> None:
    browser = Browser()
    browser.session()
    before = snapshot(garage)
    for route, method, answer in ask(browser):
        if route == PRINT:
            assert answer.status_code in {302, 405}, method
        else:
            assert answer.status_code == 401, (route, method, answer.status_code)
        assert b"XSR" not in answer.content
    assert snapshot(garage) == before


def test_a_file_cannot_be_sent_into_another_garage(garage: Garage) -> None:
    vehicle = add_vehicle(garage, "XSR 155")
    budi = User.objects.create_superuser("budi", PASSWORD)
    browser = Browser()
    browser.login("budi")
    before = snapshot(garage)
    own = ensure_personal_garage(budi)
    for target in (garage, own):
        answer = browser.upload(
            f"garages/{target.pk}/attachments/{uuid4()}/",
            vehicle_id=str(vehicle.pk),
            file=SimpleUploadedFile("receipt.pdf", b"%PDF-1.4\n%%EOF"),
        )
        assert answer.status_code == 404
    assert snapshot(garage) == before
