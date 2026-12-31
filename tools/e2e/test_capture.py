"""Log odometer readings in the running installation, with SQLite in the browser's own storage."""

import sys
import time
from collections.abc import Callable
from datetime import UTC, datetime, timedelta
from typing import Any
from uuid import uuid4

import pytest
from phone import HOME, ORIGIN, Phone, eventually, pending, said
from playwright.sync_api import Route, expect
from test_vehicles import add_through_api, garage_id, vehicles

NewOwner = Callable[..., Phone]
READINGS = "**/api/v1/garages/*/records/readings/"
TARGET_MS = 5000

# Every file in the browser's private storage, with its size.
STORED = """async () => {
  const found = {};
  const walk = async (folder, path) => {
    for await (const [name, entry] of folder.entries()) {
      if (entry.kind === 'directory') await walk(entry, `${path}${name}/`);
      else found[path + name] = (await entry.getFile()).size;
    }
  };
  await walk(await navigator.storage.getDirectory(), '');
  return found;
}"""
KEPT = """async () => {
  const files = [];
  for (const key of await caches.keys())
    for (const request of await (await caches.open(key)).keys()) files.push(request.url);
  return files.join(' ');
}"""


@pytest.fixture
def rider(new_owner: NewOwner) -> Callable[..., Phone]:
    """An owner with one motorcycle, looking at its dashboard."""

    def create(*arguments: object, path: str = "/", **options: object) -> Phone:
        phone = new_owner(*arguments, **options)
        add_through_api(phone, "XSR 155", "motorcycle", "combustion")
        phone.open(path)
        # The page before may still hold the database for a moment. The app then tries again after
        # five seconds.
        expect(said(phone.page, "No odometer reading yet")).to_be_visible(timeout=15_000)
        return phone

    return create


def records(phone: Phone) -> list[dict[str, Any]]:
    path = f"/api/v1/garages/{garage_id(phone)}/records/"
    found: list[dict[str, Any]] = phone.fetch(path)["records"]
    return found


def open_form(phone: Phone) -> None:
    phone.button("Add").click()
    phone.page.get_by_role("button", name="Odometer A reading on its own").click()
    expect(phone.page.get_by_role("heading", name="Odometer reading")).to_be_visible()


def type_reading(phone: Phone, value: str) -> None:
    box = phone.page.get_by_role("textbox", name="Reading")
    box.click()
    phone.page.keyboard.press("ControlOrMeta+a")
    phone.page.keyboard.type(value, delay=60)


def log(phone: Phone, value: str) -> None:
    open_form(phone)
    type_reading(phone, value)
    phone.button("Save reading").click()


def drums(phone: Phone, reading: str) -> Any:
    """Home's wheels, by what they say to a screen reader."""
    return said(phone.page, f"Odometer: {reading}\u00a0km").first


# Safari and Firefox run the second one, compiled to JavaScript instead of WebAssembly.
@pytest.mark.parametrize("renderer", ["", "?renderer=canvaskit"])
def test_a_reading_is_saved_within_five_seconds(
    rider: NewOwner, renderer: str, capfd: pytest.CaptureFixture[str]
) -> None:
    phone = rider(path=f"/{renderer}")
    page = phone.page
    started = time.monotonic()
    phone.button("Add").click()
    page.get_by_role("button", name="Odometer A reading on its own").click()
    type_reading(phone, "18742.5")
    phone.button("Save reading").click()
    expect(page.get_by_role("group", name="Saved").first).to_be_visible()
    elapsed = round((time.monotonic() - started) * 1000)
    with capfd.disabled():
        print(f"\nAdd to saved{renderer}: {elapsed} ms of {TARGET_MS}", file=sys.stderr)
    assert elapsed <= TARGET_MS

    expect(drums(phone, "18,742.5")).to_be_visible()
    eventually(lambda: len(records(phone)) == 1)
    [saved] = records(phone)
    assert saved["reading"] == {
        "entered_value": "18742.5",
        "entered_unit": "km",
        "odometer_km": "18742.5",
        "meter_change": "none",
        "meter_end_value": None,
    }
    expect(pending(page)).to_have_count(0)
    phone.shot(f"reading-saved{renderer[1:]}")
    assert any(
        name.startswith("drift_db/") and size > 0 for name, size in page.evaluate(STORED).items()
    )
    assert page.evaluate("indexedDB.databases()") == []


def test_an_offline_reading_survives_a_reload_and_arrives_once(rider: NewOwner) -> None:
    phone = rider(intercepts=True)
    page = phone.page
    needed = ("sqlite3.", "drift_worker.", "main.dart", "skwasm.wasm")
    eventually(lambda: all(name in page.evaluate(KEPT) for name in needed))

    phone.context.set_offline(True)
    log(phone, "18742")
    expect(page.get_by_role("group", name="Saved on this device", exact=True).first).to_be_visible()
    expect(page).to_have_url(HOME)
    expect(drums(phone, "18,742")).to_be_visible()
    expect(pending(page).first).to_be_visible()
    phone.shot("reading-offline-home")
    phone.button("History").click()
    expect(said(page, "18,742\u00a0km").first).to_be_visible()
    expect(pending(page).first).to_be_visible()
    phone.shot("reading-offline-history")
    assert records(phone) == []

    page.reload()
    phone.ready()
    expect(said(page, "18,742\u00a0km").first).to_be_visible()
    expect(pending(page).first).to_be_visible()
    stored = page.evaluate(STORED)
    assert any(name.startswith("drift_db/") and size > 0 for name, size in stored.items()), stored

    # The server is back, yet the reading itself cannot get out.
    page.route(READINGS, lambda route: route.abort())
    phone.context.set_offline(False)
    expect(said(page, "18,742\u00a0km").first).to_be_visible()
    expect(pending(page).first).to_be_visible()
    phone.button("Home").click()
    expect(drums(phone, "18,742")).to_be_visible()
    assert records(phone) == []

    page.unroute(READINGS)
    page.get_by_role("button", name="Sync: 1 waiting").click()
    phone.shot("reading-sync-sheet")
    phone.button("Sync now").click()
    expect(said(page, "Everything is synced").first).to_be_visible()
    phone.button("Close").last.click()
    expect(pending(page)).to_have_count(0)
    expect(page.get_by_role("button", name="Sync:")).to_have_count(0)
    assert [record["reading"]["entered_value"] for record in records(phone)] == ["18742.0"]
    phone.console.clear()  # The failed requests are this test's own doing.


def test_a_lost_answer_is_retried_without_a_second_record(rider: NewOwner) -> None:
    phone = rider(intercepts=True)
    page = phone.page
    sent: list[tuple[str, int]] = []

    def lose_the_first_answer(route: Route) -> None:
        answer = route.fetch()  # The server has committed by the time this returns.
        sent.append((route.request.post_data_json["client_id"], answer.status))
        if len(sent) == 1:
            route.abort("connectionreset")
        else:
            route.fulfill(response=answer)

    page.route(READINGS, lose_the_first_answer)
    log(phone, "18742")
    eventually(lambda: len(records(phone)) == 1)
    expect(pending(page).first).to_be_visible()
    [first] = records(phone)
    # Nobody touches the phone. The app tries again by itself.
    expect(pending(page)).to_have_count(0, timeout=20_000)
    assert [status for _, status in sent] == [201, 200]
    assert {client_id for client_id, _ in sent} == {first["client_id"]}
    assert records(phone) == [first]
    phone.console.clear()


@pytest.mark.parametrize("renderer", ["", "?renderer=canvaskit"])
def test_full_storage_confirms_nothing_and_keeps_the_form(rider: NewOwner, renderer: str) -> None:
    phone = rider(path=f"/{renderer}")
    page = phone.page
    open_form(phone)
    type_reading(phone, "18742")
    note = "Before the Bandung trip"
    phone.enter("Note (optional)", note)

    # The browser itself refuses to store another byte.
    devtools = phone.context.new_cdp_session(page)
    devtools.send("Storage.overrideQuotaForOrigin", {"origin": ORIGIN, "quotaSize": 1})
    for _ in range(2):
        phone.button("Save reading").click()
        # Flutter can still expose the previous failure until the next semantics update.
        page.evaluate(
            "() => new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))"
        )
        expect(phone.button("Saving…")).to_have_count(0, timeout=15_000)
        expect(said(page, "Not saved.").first).to_be_visible()
        expect(phone.button("Save reading")).to_be_enabled(timeout=15_000)
    expect(page.get_by_role("group", name="Saved on this device", exact=True)).to_have_count(0)
    expect(page.get_by_role("textbox", name="Reading")).to_have_value("18742")
    expect(page.get_by_role("textbox", name="Note (optional)")).to_have_value(note)
    phone.shot(f"reading-storage-full{renderer[1:]}")
    assert records(phone) == []

    devtools.send("Storage.overrideQuotaForOrigin", {"origin": ORIGIN})
    phone.button("Save reading").click()
    expect(drums(phone, "18,742")).to_be_visible()
    eventually(lambda: len(records(phone)) == 1)
    assert records(phone)[0]["notes"] == note
    page.reload()
    phone.ready()
    expect(drums(phone, "18,742")).to_be_visible()
    phone.console.clear()


def test_without_private_storage_nothing_falls_back_or_pretends(rider: NewOwner) -> None:
    phone = rider(service_workers="block")
    page = phone.page

    def drop_isolation(route: Route) -> None:
        answer = route.fetch()
        dropped = {"cross-origin-opener-policy", "cross-origin-embedder-policy"}
        headers = {k: v for k, v in answer.headers.items() if k.lower() not in dropped}
        route.fulfill(response=answer, headers=headers)

    # Chromium needs both headers for SQLite in private storage. IndexedDB would still work.
    page.route(ORIGIN + "/", drop_isolation)
    phone.open("/")
    assert page.evaluate("crossOriginIsolated") is False
    log(phone, "18742")
    expect(said(page, "can’t store records safely").first).to_be_visible()
    expect(page.get_by_role("textbox", name="Reading")).to_have_value("18742")
    assert records(phone) == []
    assert page.evaluate("indexedDB.databases()") == []
    phone.console.clear()  # Playwright reports that it blocked the service worker.


def seed(phone: Phone, value: str, *, days_ago: int) -> None:
    """A reading from another device."""
    token = phone.fetch("/api/v1/auth/session/")["csrf_token"]
    answer = phone.context.request.post(
        f"{ORIGIN}/api/v1/garages/{garage_id(phone)}/records/readings/",
        data={
            "client_id": str(uuid4()),
            "vehicle_id": vehicles(phone)[0]["id"],
            "occurred_at": (datetime.now(UTC) - timedelta(days=days_ago)).isoformat(),
            "entered_value": value,
            "entered_unit": "km",
        },
        headers={"X-CSRFToken": token},
    )
    assert answer.status == 201, answer.text()


def distance(phone: Phone) -> dict[str, Any]:
    """What the server makes of the same readings."""
    vehicle = vehicles(phone)[0]["id"]
    path = f"/api/v1/garages/{garage_id(phone)}/vehicles/{vehicle}/distance/"
    found: dict[str, Any] = phone.fetch(path)
    return found


def backdate(phone: Phone, days: int) -> None:
    page = phone.page
    page.get_by_role("button", name="Date and time").click()
    page.get_by_role("button", name="Switch to input").click()
    day = datetime.now() - timedelta(days=days)
    box = page.get_by_role("textbox", name="Enter Date")
    box.click()
    page.keyboard.press("ControlOrMeta+a")
    page.keyboard.type(f"{day:%m/%d/%Y}", delay=30)
    phone.button("OK").click()  # The day, and then the time it already is.
    expect(page.get_by_role("button", name="Switch to text input mode")).to_be_visible()
    phone.button("OK").click()
    expect(page.get_by_role("button", name=f"{day:%b} {day.day}, {day.year}")).to_be_visible()


def test_a_backdated_reading_warns_and_never_moves_the_odometer(rider: NewOwner) -> None:
    phone = rider()
    page = phone.page
    seed(phone, "48204", days_ago=30)
    seed(phone, "48612", days_ago=2)
    phone.open("/")
    expect(drums(phone, "48,612")).to_be_visible()

    open_form(phone)
    type_reading(phone, "4841")
    backdate(phone, 15)
    phone.button("Save reading").click()
    expect(said(page, "Lower than the 48,204\u00a0km").first).to_be_visible()
    phone.shot("meter-warning")
    assert len(records(phone)) == 2
    time.sleep(0.4)  # A double tap does not count as an answer.
    phone.button("Save anyway").click()
    eventually(lambda: len(records(phone)) == 3)
    expect(drums(phone, "48,612")).to_be_visible()
    expect(said(page, "Vehicle distance")).to_have_count(0)
    phone.button("History").click()
    expect(said(page, "it isn’t counted").first).to_be_visible()
    expect(said(page, "+408\u00a0km").first).to_be_visible()
    found = distance(phone)
    assert (found["distance_km"], found["complete"]) == ("48612.0", False)
    assert [row["problem"] for row in found["readings"]] == ["none", "out_of_line", "none"]

    # Today's odometer fell and nobody says why. That is kept, flagged and never a negative trip.
    log(phone, "12")
    expect(said(page, "Lower than the 48,612\u00a0km").first).to_be_visible()
    time.sleep(0.4)
    phone.button("Save anyway").click()
    expect(said(page, "Vehicle distance at least 48,612\u00a0km").first).to_be_visible()
    expect(said(page, "Lower than the reading before it.").first).to_be_visible()
    phone.shot("meter-history-unresolved")
    phone.button("Home").click()
    expect(drums(phone, "12")).to_be_visible()
    expect(said(page, "At least 48,612\u00a0km").first).to_be_visible()
    expect(said(page, "Some distance is unknown.").first).to_be_visible()
    phone.shot("meter-home-unresolved")
    eventually(lambda: len(records(phone)) == 4)
    found = distance(phone)
    assert (found["distance_km"], found["complete"]) == ("48612.0", False)
    assert (found["readings"][-1]["trip_km"], found["readings"][-1]["problem"]) == (
        None,
        "unexplained_drop",
    )


def test_a_replacement_and_a_rollover_keep_the_vehicle_distance(rider: NewOwner) -> None:
    phone = rider()
    page = phone.page
    seed(phone, "48612", days_ago=2)
    phone.open("/")
    expect(drums(phone, "48,612")).to_be_visible()

    open_form(phone)
    type_reading(phone, "0")
    phone.button("Replaced").click()
    phone.enter("Last reading of the old odometer (km)", "48700")
    phone.shot("meter-replacement")
    phone.button("Save reading").click()
    expect(drums(phone, "0")).to_be_visible()
    expect(said(page, "48,700\u00a0km").first).to_be_visible()

    log(phone, "99688")
    expect(drums(phone, "99,688")).to_be_visible()
    open_form(phone)
    type_reading(phone, "40")
    phone.button("Rolled over").click()
    limit = page.get_by_role("textbox", name="Rolls over at (km)")
    limit.click()  # Flutter fills in the browser's own field only while it is in use.
    expect(limit).to_have_value("100,000")
    phone.shot("meter-rollover")
    phone.button("Save reading").click()
    expect(drums(phone, "40")).to_be_visible()
    expect(said(page, "148,740\u00a0km").first).to_be_visible()
    expect(said(page, "Some distance is unknown.")).to_have_count(0)
    phone.shot("meter-home-resolved")
    phone.button("History").click()
    expect(said(page, "The old one ended at 48,700\u00a0km.").first).to_be_visible()
    expect(said(page, "Rolled over at 100,000\u00a0km.").first).to_be_visible()
    phone.shot("meter-history-resolved")

    eventually(lambda: len(records(phone)) == 4)
    found = distance(phone)
    assert (found["distance_km"], found["complete"]) == ("148740.0", True)
    assert [row["trip_km"] for row in found["readings"]] == [None, "88.0", "99688.0", "352.0"]


def test_offline_note_keeps_its_reading_and_tags(rider: NewOwner) -> None:
    phone = rider()
    page = phone.page
    eventually(lambda: "drift_worker." in page.evaluate(KEPT))
    phone.context.set_offline(True)
    phone.button("Add").click()
    page.get_by_role("button", name="Note").click()
    phone.enter("Observation", "Front brake squeaks")
    phone.enter("Odometer (optional) (km)", "1250.5")
    phone.enter("Tags (comma separated)", "rain, brakes")
    phone.button("Save note").click()
    expect(page.get_by_role("group", name="Saved on this device", exact=True).first).to_be_visible()
    phone.button("History").click()
    expect(said(page, "Front brake squeaks").first).to_be_visible()
    page.reload()
    phone.ready()
    expect(said(page, "Front brake squeaks").first).to_be_visible()
    assert not records(phone)
    phone.context.set_offline(False)
    eventually(lambda: len(records(phone)) == 1)
    expect(pending(page)).to_have_count(0, timeout=15_000)
    [saved] = records(phone)
    assert saved["record_type"] == "note"
    assert saved["notes"] == "Front brake squeaks"
    assert saved["note"]["tags"] == ["rain", "brakes"]
    assert saved["reading"]["entered_value"] == "1250.5"
    said(page, "Front brake squeaks").first.click()
    phone.button("Edit record").click()
    phone.enter("Observation", "Only after rain")
    phone.button("Save changes").click()
    expect(said(page, "Only after rain").first).to_be_visible()
    [edited] = records(phone)
    assert edited["id"] == saved["id"]
    assert edited["version"] == 2
    assert edited["notes"] == "Only after rain"
    assert edited["note"] == saved["note"]
    assert edited["reading"] == saved["reading"]
    phone.button("Delete record").click()
    phone.button("Delete permanently").click()
    eventually(lambda: not records(phone))
    expect(said(page, "Only after rain")).to_have_count(0)
    phone.console[:] = [
        message
        for message in phone.console
        if "net::ERR_INTERNET_DISCONNECTED" not in message or "/api/v1/" not in message
    ]


def test_undo_before_and_after_sync(rider: NewOwner) -> None:
    phone = rider()
    page = phone.page
    eventually(lambda: "drift_worker." in page.evaluate(KEPT))
    phone.context.set_offline(True)
    log(phone, "100")
    phone.button("Undo").click()
    expect(said(page, "Entry removed").first).to_be_visible()
    page.reload()
    phone.ready()
    expect(said(page, "No odometer reading yet")).to_be_visible()
    phone.context.set_offline(False)

    # A new save flushes the queue. Only this reading may reach the server.
    log(phone, "200")
    expect(phone.button("Undo")).to_be_visible()
    eventually(lambda: len(records(phone)) == 1)
    [saved] = records(phone)
    assert saved["reading"]["entered_value"] == "200.0"
    phone.button("Undo").click()
    expect(said(page, "Entry removed").first).to_be_visible()
    expect(said(page, "No odometer reading yet")).to_be_visible()
    assert records(phone) == []
    phone.console[:] = [
        message
        for message in phone.console
        if "net::ERR_INTERNET_DISCONNECTED" not in message or "/api/v1/" not in message
    ]
