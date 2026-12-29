"""Add, switch and archive vehicles in the running installation, one fresh account per test."""

import re
import zlib
from collections.abc import Callable
from typing import Any

import pytest
from phone import (
    HOME,
    ORIGIN,
    PASSWORD,
    Phone,
    compose,
    eventually,
    make_proof_old,
    said,
    status,
)
from playwright.sync_api import expect

NewOwner = Callable[..., Phone]


def photo(color: bytes = b"\xff\x74\x33") -> bytes:
    """A small PNG, written by hand because this environment has no image library."""

    def chunk(kind: bytes, data: bytes) -> bytes:
        check = zlib.crc32(kind + data).to_bytes(4)
        return len(data).to_bytes(4) + kind + data + check

    width, height = 480, 300
    size = width.to_bytes(4) + height.to_bytes(4) + bytes([8, 2, 0, 0, 0])
    pixels = zlib.compress((b"\0" + color * width) * height)
    end = chunk(b"IEND", b"")
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", size) + chunk(b"IDAT", pixels) + end


def at(phone: Phone, path: str) -> None:
    expect(phone.page).to_have_url(ORIGIN + path)


def row(phone: Phone, name: str) -> Any:
    """A button that starts with a vehicle's name and goes on to describe it."""
    return phone.page.get_by_role("button", name=re.compile(f"^{re.escape(name)}\\s"))


def garage_id(phone: Phone) -> str:
    answer = phone.context.request.get(f"{ORIGIN}/api/v1/garages/").json()
    return str(answer["personal_garage"]["id"])


def vehicles(phone: Phone) -> list[dict[str, Any]]:
    url = f"{ORIGIN}/api/v1/garages/{garage_id(phone)}/vehicles/?include_archived=true"
    found: list[dict[str, Any]] = phone.context.request.get(url).json()["vehicles"]
    return found


def write(phone: Phone, label: str, value: str) -> None:
    box = phone.page.get_by_role("textbox", name=label)
    box.click()
    phone.page.keyboard.press("ControlOrMeta+a")
    phone.page.keyboard.type(value, delay=10)


def fill_form(phone: Phone, name: str, vehicle_class: str, powertrain: str) -> None:
    write(phone, "Name", name)
    phone.button(vehicle_class).click()
    phone.button(powertrain).click()


def add_through_api(phone: Phone, name: str, vehicle_class: str, powertrain: str) -> str:
    api = phone.context.request
    token = api.get(f"{ORIGIN}/api/v1/auth/session/").json()["csrf_token"]
    answer = api.post(
        f"{ORIGIN}/api/v1/garages/{garage_id(phone)}/vehicles/",
        data={"name": name, "vehicle_class": vehicle_class, "powertrain": powertrain},
        headers={"X-CSRFToken": token},
    )
    assert answer.status == 201, answer.text()
    return str(answer.json()["id"])


@pytest.mark.parametrize(
    ("theme", "width", "height"), [("dark", 393, 852), ("light", 280, 653), ("light", 1180, 800)]
)
def test_the_first_vehicle_opens_directly_and_the_second_unlocks_all_vehicles(
    new_owner: NewOwner, theme: str, width: int, height: int
) -> None:
    phone = new_owner(theme, width, height)
    page = phone.page
    expect(page.get_by_text("No vehicles yet")).to_be_visible()
    phone.button("Add vehicle").click()
    at(phone, "/vehicles/new")
    phone.button("Save vehicle").click()
    expect(said(page, "Choose a powertrain.").first).to_be_visible()
    assert vehicles(phone) == []

    fill_form(phone, "XSR 155", "Motorcycle", "Combustion")
    phone.shot(f"vehicle-new-{theme}-{width}")
    phone.button("Save vehicle").click()
    expect(page).to_have_url(HOME)
    expect(page.get_by_text("No odometer reading yet")).to_be_visible()
    expect(phone.button("XSR 155")).to_be_visible()
    phone.shot(f"vehicle-{theme}-{width}")

    page.reload()
    phone.ready()
    expect(page.get_by_text("No odometer reading yet")).to_be_visible()

    phone.button("XSR 155").click()
    expect(page.get_by_role("heading", name="Choose a vehicle")).to_be_visible()
    expect(row(phone, "All vehicles")).to_have_count(0)
    phone.button("Add vehicle").click()
    fill_form(phone, "Ioniq 5", "Car", "Battery electric")
    phone.button("Save vehicle").click()
    expect(phone.button("Ioniq 5")).to_be_visible()

    page.reload()
    phone.ready()
    expect(page.get_by_role("heading", name="All vehicles")).to_be_visible()
    expect(row(phone, "XSR 155")).to_be_visible()
    expect(row(phone, "Ioniq 5")).to_be_visible()
    phone.shot(f"all-vehicles-{theme}-{width}")
    assert [(v["name"], v["vehicle_class"], v["powertrain"]) for v in vehicles(phone)] == [
        ("XSR 155", "motorcycle", "combustion"),
        ("Ioniq 5", "car", "battery_electric"),
    ]


def test_switching_keeps_the_destination_and_add_follows_the_powertrain(
    new_owner: NewOwner,
) -> None:
    phone = new_owner()
    page = phone.page
    for entry in (
        ("Avanza", "car", "combustion"),
        ("Ioniq 5", "car", "battery_electric"),
        ("Outlander", "car", "plug_in_hybrid"),
    ):
        add_through_api(phone, *entry)
    page.reload()
    phone.ready()
    for name, path in (("History", "/history"), ("Care", "/care"), ("Stats", "/stats")):
        phone.button(name).click()
        phone.button("All vehicles").click()
        row(phone, "Ioniq 5").click()
        at(phone, path)
        expect(phone.button("Ioniq 5")).to_be_visible()
        phone.button("Ioniq 5").click()
        row(phone, "All vehicles").click()
        at(phone, path)
        expect(phone.button("All vehicles")).to_be_visible()

    # Ioniq 5 was used last, so a new record starts with it.
    phone.button("Add").click()
    expect(page.get_by_role("button", name=re.compile("^Charging"))).to_be_visible()
    expect(page.get_by_role("button", name=re.compile("^Fuel"))).to_have_count(0)
    for name, fuel, charging in (("Avanza", 1, 0), ("Outlander", 1, 1)):
        page.get_by_role("button", name=re.compile(r"\sCar, ")).first.click()
        row(phone, name).last.click()
        expect(page.get_by_role("button", name=re.compile("^Fuel"))).to_have_count(fuel)
        expect(page.get_by_role("button", name=re.compile("^Charging"))).to_have_count(charging)
    page.get_by_role("button", name=re.compile("^Charging")).click()
    expect(said(page, "Charging can’t be logged yet")).to_be_visible()


def test_a_photo_is_private_and_disappears_with_the_session(new_owner: NewOwner) -> None:
    phone = new_owner()
    page = phone.page
    vehicle = add_through_api(phone, "Avanza", "car", "combustion")
    url = f"/api/v1/garages/{garage_id(phone)}/vehicles/{vehicle}/photo/"
    assert status(phone, url) == 404
    phone.open(f"/vehicles/{vehicle}/edit")
    page.get_by_role("button", name=re.compile("^Photo")).click()
    with page.expect_file_chooser() as chooser:
        phone.button("Add photo").click()
    chooser.value.set_files({"name": "me.png", "mimeType": "image/png", "buffer": photo()})
    expect(phone.button("Remove photo")).to_be_visible()
    with page.expect_response(lambda answer: answer.url.endswith(url)) as loaded:
        phone.button("Save changes").click()
    assert loaded.value.status == 200
    at(phone, f"/vehicles/{vehicle}")
    phone.shot("vehicle-photo")

    answer = phone.context.request.get(ORIGIN + url)
    assert (answer.status, answer.headers["content-type"]) == (200, "image/jpeg")
    assert answer.headers["cache-control"] == "private, no-cache"
    assert answer.headers["cross-origin-resource-policy"] == "same-origin"
    assert answer.body()[:3] == b"\xff\xd8\xff"
    # The browser itself may read it with the session cookie, and the worker sees the same volume.
    shown = "url => fetch(url).then(answer => answer.status)"
    assert page.evaluate(shown, url) == 200
    listing = compose("exec", "-T", "worker", "find", "/media", "-name", "*.jpg", "-perm", "600")
    assert f"/vehicles/{vehicle}/" in listing

    other = phone.context.browser.new_context()  # type: ignore[union-attr]
    assert other.request.get(ORIGIN + url).status == 401
    other.close()

    page.reload()
    phone.ready()
    phone.button("Settings").click()
    phone.button("Sign out").click()
    expect(page).to_have_url(re.compile("/sign-in$"))
    phone.refusals_expected = True
    assert status(phone, url) == 401
    assert page.evaluate(shown, url) == 401, "a copy in the browser's cache is not shown either"


def test_nobody_else_can_reach_a_vehicle(new_owner: NewOwner) -> None:
    phone, stranger = new_owner(), new_owner()
    vehicle = add_through_api(phone, "Avanza", "car", "combustion")
    base = f"/api/v1/garages/{garage_id(phone)}/vehicles/"
    assert status(phone, f"{base}{vehicle}/") == 200
    for path in (base, f"{base}{vehicle}/", f"{base}{vehicle}/photo/"):
        assert status(stranger, path) == 404


def test_archive_restore_and_permanent_deletion(new_owner: NewOwner) -> None:
    phone = new_owner()
    page = phone.page
    avanza = add_through_api(phone, "Avanza", "car", "combustion")
    vario = add_through_api(phone, "Vario 125", "motorcycle", "combustion")
    page.reload()
    phone.ready()
    phone.button("All vehicles").click()
    row(phone, "Manage vehicles").click()
    at(phone, "/vehicles")
    row(phone, "Vario 125").click()
    at(phone, f"/vehicles/{vario}")
    phone.button("Archive vehicle").click()
    expect(said(page, "Archived on")).to_be_visible()
    phone.shot("vehicle-archived")
    page.go_back()
    at(phone, "/vehicles")

    page.goto(ORIGIN)
    phone.ready()
    # One active vehicle is left, so it opens directly.
    expect(phone.button("Avanza")).to_be_visible()
    assert [v["archived_at"] is None for v in vehicles(phone)] == [True, False]

    phone.open(f"/vehicles/{vario}")
    phone.button("Restore vehicle").click()
    expect(phone.button("Archive vehicle")).to_be_visible()
    assert all(v["archived_at"] is None for v in vehicles(phone))

    # Old proof stops the deletion, and turning back keeps the vehicle.
    make_proof_old(phone.username)
    phone.refusals_expected = True
    phone.button("Delete permanently").click()
    at(phone, f"/vehicles/{vario}/delete")
    phone.button("Delete Vario 125 permanently").click()
    expect(page.get_by_role("textbox", name="Password")).to_be_visible()
    phone.shot("vehicle-delete-confirm")
    page.go_back()
    at(phone, f"/vehicles/{vario}")
    assert len(vehicles(phone)) == 2

    phone.button("Delete permanently").click()
    phone.button("Delete Vario 125 permanently").click()
    phone.enter("Password", PASSWORD)
    phone.button("Delete Vario 125 permanently").click()
    at(phone, "/vehicles")
    assert [v["id"] for v in vehicles(phone)] == [avanza]


def test_details_survive_and_back_keeps_a_draft(new_owner: NewOwner) -> None:
    phone = new_owner()
    page = phone.page
    vehicle = add_through_api(phone, "Avanza", "car", "combustion")
    phone.open(f"/vehicles/{vehicle}")
    phone.button("Edit").click()
    page.get_by_role("button", name=re.compile("^Ownership")).click()
    write(phone, "Purchase price (IDR)", "251,900,000")
    page.go_back()
    at(phone, f"/vehicles/{vehicle}")
    phone.button("Edit").click()
    expect(said(page, "unsaved changes")).to_be_visible()
    phone.button("Save changes").click()
    at(phone, f"/vehicles/{vehicle}")
    expect(page.get_by_text("Rp\u00a0251,900,000")).to_be_visible()
    eventually(lambda: vehicles(phone)[0]["purchase_price"] == "251900000.000")
    assert vehicles(phone)[0]["purchase_currency"] == "IDR"
