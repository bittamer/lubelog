"""Open the garage again in a browser that can no longer reach the running installation."""

import base64
import re
import time
from collections.abc import Callable
from typing import Any
from uuid import uuid4

import pytest
from phone import HOME, ORIGIN, SIGN_IN, NewPhone, Phone, add_account, eventually, pending, said
from playwright.sync_api import expect
from test_capture import KEPT, drums, log, records
from test_vehicles import add_through_api, garage_id, photo, row

NewOwner = Callable[..., Phone]
OFFLINE = "Sync: can’t reach Odometrix"
BLUE = b"\x20\x40\xe0"
# How much of a screenshot is nearly the blue of the photo below. Nothing else in the app is blue.
BLUENESS = """async shot => {
  const image = new Image();
  image.src = 'data:image/png;base64,' + shot;
  await image.decode();
  const canvas = Object.assign(document.createElement('canvas'),
    { width: image.width, height: image.height });
  const context = canvas.getContext('2d');
  context.drawImage(image, 0, 0);
  const { data } = context.getImageData(0, 0, image.width, image.height);
  let blue = 0;
  for (let i = 0; i < data.length; i += 4)
    if (Math.abs(data[i] - 32) + Math.abs(data[i + 1] - 64) + Math.abs(data[i + 2] - 224) < 40)
      blue++;
  return blue;
}"""


def write(phone: Phone, method: str, path: str, **body: Any) -> Any:
    """Call the API as another device of the same owner would."""
    api = phone.context.request
    token = api.get(f"{ORIGIN}/api/v1/auth/session/").json()["csrf_token"]
    answer = api.fetch(
        f"{ORIGIN}/api/v1/garages/{garage_id(phone)}/{path}",
        method=method,
        headers={"X-CSRFToken": token},
        **body,
    )
    assert answer.ok, answer.text()
    return answer


def add_reading(phone: Phone, vehicle: str, value: str, at: str) -> None:
    reading = {"client_id": str(uuid4()), "vehicle_id": vehicle, "occurred_at": at}
    reading |= {"entered_value": value, "entered_unit": "km"}
    write(phone, "POST", "records/readings/", data=reading)


def kept_for_offline(phone: Phone) -> None:
    needed = ("sqlite3.", "drift_worker.", "main.dart", "wasm")
    eventually(lambda: all(name in phone.page.evaluate(KEPT) for name in needed))


def reload_offline(phone: Phone) -> None:
    phone.context.set_offline(True)
    phone.page.reload()
    phone.ready()


def blueness(phone: Phone) -> int:
    shot = base64.b64encode(phone.page.screenshot()).decode()
    found: int = phone.page.evaluate(BLUENESS, shot)
    return found


# Safari and Firefox run the second one, compiled to JavaScript instead of WebAssembly.
@pytest.mark.parametrize("renderer", ["", "?renderer=canvaskit"])
def test_the_garage_reopens_without_the_server(new_owner: NewOwner, renderer: str) -> None:
    phone = new_owner(intercepts=True)
    page = phone.page
    page.goto("about:blank")  # An open app could fetch Vario's records before it is archived.
    avanza = add_through_api(phone, "Avanza", "car", "combustion")
    xsr = add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    vario = add_through_api(phone, "Vario 125", "motorcycle", "combustion")
    add_reading(phone, avanza, "48612", "2026-12-14T05:00:00Z")
    add_reading(phone, xsr, "18742", "2026-12-15T05:00:00Z")
    add_reading(phone, vario, "40000", "2026-12-02T05:00:00Z")
    write(phone, "POST", f"vehicles/{vario}/archive/")
    picture = {"name": "a.png", "mimeType": "image/png", "buffer": photo(BLUE)}
    write(phone, "PUT", f"vehicles/{avanza}/photo/", multipart={"photo": picture})

    # Overview requests archived histories. Keep this one unavailable until reconnect.
    archive = re.compile(rf"/records/\?.*vehicle_id={vario}")
    page.route(archive, lambda route: route.abort())
    phone.open(f"/{renderer}")
    expect(row(phone, "XSR 155")).to_be_visible()
    eventually(lambda: blueness(phone) > 500)
    phone.button("History").click()
    # Both come from this device's storage, so seeing them means they are in it.
    expect(said(page, "48,612\u00a0km").first).to_be_visible()
    expect(page.get_by_role("button", name=re.compile("^1 record isn’t"))).to_be_visible()
    phone.button("Home").click()
    kept_for_offline(phone)

    reload_offline(phone)
    expect(page.get_by_role("heading", name="All vehicles")).to_be_visible()
    expect(phone.button(OFFLINE)).to_be_visible()
    eventually(lambda: blueness(phone) > 500)
    expect(said(page, "Archived history unverified").first).to_be_visible()
    phone.shot(f"offline-home{renderer[1:]}")
    row(phone, "XSR 155").click()
    expect(drums(phone, "18,742")).to_be_visible()
    phone.button("History").click()
    expect(said(page, "18,742\u00a0km").first).to_be_visible()
    phone.button("XSR 155").click()
    row(phone, "Avanza").click()
    expect(said(page, "48,612\u00a0km").first).to_be_visible()
    expect(said(page, "18,742\u00a0km")).to_have_count(0)

    # The archived vehicle could not load. Its month says so instead of looking complete.
    phone.button("Avanza").click()
    row(phone, "All vehicles").click()
    expect(said(page, "Partial").first).to_be_visible()
    page.get_by_role("button", name=re.compile("^1 record isn’t")).click()
    expect(said(page, "Vario 125’s records load once").first).to_be_visible()
    phone.shot(f"offline-history{renderer[1:]}")
    phone.open(f"/vehicles/{vario}/history")
    expect(said(page, "These records aren’t on this device yet").first).to_be_visible()
    expect(said(page, "Nothing logged yet")).to_have_count(0)

    page.unroute(archive)
    # Nobody touches the phone. The records come with the connection, and then stay.
    phone.context.set_offline(False)
    expect(said(page, "40,000\u00a0km").first).to_be_visible(timeout=20_000)
    expect(phone.button(OFFLINE)).to_have_count(0)
    reload_offline(phone)
    expect(said(page, "40,000\u00a0km").first).to_be_visible()
    expect(said(page, "aren’t on this device")).to_have_count(0)

    # What opens the garage offline is no key to the server.
    kept = str(page.evaluate("JSON.stringify(localStorage)"))
    cookies = [str(cookie["value"]) for cookie in phone.context.cookies(ORIGIN)]
    assert phone.username in kept
    assert cookies
    assert not any(cookie in kept for cookie in cookies)
    assert "csrf" not in kept
    phone.console.clear()  # The failed requests are this test's own doing.


def test_a_reading_after_an_offline_start_arrives_once(new_owner: NewOwner) -> None:
    phone = new_owner()
    add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    phone.open("/")
    expect(said(phone.page, "No odometer reading yet")).to_be_visible()
    kept_for_offline(phone)
    reload_offline(phone)
    # Synced and still empty, so it may say so.
    expect(said(phone.page, "No odometer reading yet")).to_be_visible()
    log(phone, "18900")
    expect(pending(phone.page).first).to_be_visible()
    reload_offline(phone)
    expect(drums(phone, "18,900")).to_be_visible()
    phone.context.set_offline(False)
    expect(pending(phone.page)).to_have_count(0, timeout=20_000)
    assert [record["reading"]["entered_value"] for record in records(phone)] == ["18900.0"]
    phone.console.clear()


def test_a_garage_that_never_arrived_is_not_called_empty(new_phone: NewPhone) -> None:
    phone = new_phone("light", intercepts=True)
    page = phone.page
    phone.username = f"rider-{uuid4().hex[:8]}"
    add_account(phone.username)
    page.route("**/api/v1/garages/", lambda route: route.abort())
    phone.open("/")
    phone.sign_in()
    kept_for_offline(phone)
    reload_offline(phone)
    expect(said(page, "Your vehicles aren’t on this device yet").first).to_be_visible()
    expect(said(page, "No vehicles yet")).to_have_count(0)
    phone.shot("offline-missing")

    page.unroute("**/api/v1/garages/")
    phone.context.set_offline(False)
    expect(said(page, "No vehicles yet").first).to_be_visible(timeout=20_000)
    expect(phone.button(OFFLINE)).to_have_count(0)  # The sync that keeps the copy is done.
    reload_offline(phone)
    expect(said(page, "No vehicles yet").first).to_be_visible()
    expect(said(page, "aren’t on this device")).to_have_count(0)
    phone.console.clear()


def test_a_server_that_hangs_does_not_hold_up_the_garage(new_owner: NewOwner) -> None:
    phone = new_owner(intercepts=True)
    page = phone.page
    add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    phone.open("/")
    expect(said(page, "No odometer reading yet")).to_be_visible()
    page.route("**/api/**", lambda route: None)  # Never answered.
    started = time.monotonic()
    page.reload()
    phone.ready()
    expect(phone.button("XSR 155")).to_be_visible()
    assert time.monotonic() - started < 10
    expect(phone.button(OFFLINE)).to_be_visible()
    phone.console.clear()


def test_signing_out_closes_the_garage_offline_too(new_owner: NewOwner) -> None:
    phone = new_owner()
    page = phone.page
    vehicle = add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    add_reading(phone, vehicle, "18742", "2026-12-15T05:00:00Z")
    phone.open("/")
    expect(drums(phone, "18,742")).to_be_visible()
    kept_for_offline(phone)
    phone.button("Settings").click()
    phone.button("Sign out").click()
    expect(page).to_have_url(SIGN_IN)
    reload_offline(phone)
    expect(said(page, "Can’t reach Odometrix").first).to_be_visible()
    expect(said(page, "XSR 155")).to_have_count(0)
    phone.context.set_offline(False)
    phone.button("Try again").click()
    phone.sign_in()
    expect(page).to_have_url(HOME)
    expect(drums(phone, "18,742")).to_be_visible()
    phone.console.clear()


def test_an_online_event_fetches_only_the_new_reading(new_owner: NewOwner) -> None:
    phone = new_owner()
    page = phone.page
    page.goto("about:blank")
    vehicle = add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    add_reading(phone, vehicle, "18742", "2026-12-15T05:00:00Z")
    phone.open("/")
    expect(drums(phone, "18,742")).to_be_visible(timeout=15_000)

    # The visible reading and the cursor that covers it reached SQLite together.
    add_reading(phone, vehicle, "18801", "2026-12-16T05:00:00Z")
    with page.expect_response(re.compile(r"/changes/\?cursor=")) as next_page:
        page.evaluate("window.dispatchEvent(new Event('online'))")
    received = next_page.value.json()
    assert [row["reading"]["entered_value"] for row in received["records"]] == ["18801.0"]
    expect(drums(phone, "18,801")).to_be_visible()


def test_overview_includes_archived_payments_after_an_offline_restart(new_owner: NewOwner) -> None:
    phone = new_owner("dark", 320, 720)
    page = phone.page
    page.goto("about:blank")
    active = add_through_api(phone, "Avanza", "car", "combustion")
    add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    archived = add_through_api(phone, "Vario 125", "motorcycle", "combustion")
    for vehicle, price in [(active, "5000"), (archived, "2000")]:
        write(
            phone,
            "POST",
            "records/expenses/",
            data={
                "vehicle_id": vehicle,
                "client_id": str(uuid4()),
                "occurred_at": page.evaluate("new Date().toISOString()"),
                "expense": {"category": "parking"},
                "total_amount": price,
                "currency": "IDR",
            },
        )
    write(phone, "POST", f"vehicles/{archived}/archive/")
    phone.open("/")
    dial = page.get_by_role("button", name=re.compile(r"Recorded spending.*7,000", re.S))
    expect(dial).to_be_visible()
    expect(said(page, "Partial offline history")).to_have_count(0)
    dial.click()
    expect(page).to_have_url(f"{ORIGIN}/stats")
    expect(said(page, "7,000").first).to_be_visible()
    page.go_back()
    expect(dial).to_be_visible()
    kept_for_offline(phone)
    reload_offline(phone)
    expect(dial).to_be_visible()
    expect(said(page, "Archived history unverified").first).to_be_visible()
    phone.console.clear()
