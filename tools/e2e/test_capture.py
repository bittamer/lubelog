"""Log odometer readings in the running installation, with SQLite in the browser's own storage."""

import sys
import time
from collections.abc import Callable
from typing import Any

import pytest
from phone import HOME, ORIGIN, Phone, eventually, said
from playwright.sync_api import Route, expect
from test_vehicles import add_through_api, garage_id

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
    url = f"{ORIGIN}/api/v1/garages/{garage_id(phone)}/records/"
    found: list[dict[str, Any]] = phone.context.request.get(url).json()["records"]
    return found


def open_form(phone: Phone) -> None:
    phone.button("Add").click()
    phone.page.get_by_role("button", name="Odometer").click()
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
    page.get_by_role("button", name="Odometer").click()
    type_reading(phone, "18742.5")
    phone.button("Save reading").click()
    expect(said(page, "Saved").first).to_be_visible()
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
    }
    expect(said(page, "Pending")).to_have_count(0)
    phone.shot(f"reading-saved{renderer[1:]}")
    assert any(
        name.startswith("drift_db/") and size > 0 for name, size in page.evaluate(STORED).items()
    )
    assert page.evaluate("indexedDB.databases()") == []


def test_an_offline_reading_survives_a_reload_and_arrives_once(rider: NewOwner) -> None:
    phone = rider()
    page = phone.page
    needed = ("sqlite3.", "drift_worker.", "main.dart", "skwasm.wasm")
    eventually(lambda: all(name in page.evaluate(KEPT) for name in needed))

    phone.context.set_offline(True)
    log(phone, "18742")
    expect(said(page, "Saved on this device").first).to_be_visible()
    expect(page).to_have_url(HOME)
    expect(drums(phone, "18,742")).to_be_visible()
    expect(said(page, "Pending").first).to_be_visible()
    phone.shot("reading-offline-home")
    phone.button("History").click()
    expect(said(page, "18,742\u00a0km").first).to_be_visible()
    expect(said(page, "Pending").first).to_be_visible()
    phone.shot("reading-offline-history")
    assert records(phone) == []

    page.reload()
    phone.ready()
    # Browsing without the server comes with issue #13. The record is on the device regardless.
    expect(said(page, "Can’t reach Odometrix")).to_be_visible()
    stored = page.evaluate(STORED)
    assert any(name.startswith("drift_db/") and size > 0 for name, size in stored.items()), stored

    # The app starts again, yet the reading itself cannot get out.
    page.route(READINGS, lambda route: route.abort())
    phone.context.set_offline(False)
    phone.button("Try again").click()
    expect(said(page, "18,742\u00a0km").first).to_be_visible()
    expect(said(page, "Pending").first).to_be_visible()
    phone.button("Home").click()
    expect(drums(phone, "18,742")).to_be_visible()
    assert records(phone) == []

    page.unroute(READINGS)
    page.get_by_role("button", name="Sync: 1 waiting").click()
    phone.shot("reading-sync-sheet")
    phone.button("Sync now").click()
    expect(said(page, "Everything is synced").first).to_be_visible()
    phone.button("Close").last.click()
    expect(said(page, "Pending")).to_have_count(0)
    expect(page.get_by_role("button", name="Sync:")).to_have_count(0)
    assert [record["reading"]["entered_value"] for record in records(phone)] == ["18742.0"]
    phone.console.clear()  # The failed requests are this test's own doing.


def test_a_lost_answer_is_retried_without_a_second_record(rider: NewOwner) -> None:
    phone = rider()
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
    expect(said(page, "Pending").first).to_be_visible()
    [first] = records(phone)
    # Nobody touches the phone. The app tries again by itself.
    expect(said(page, "Pending")).to_have_count(0, timeout=20_000)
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
    page.get_by_role("textbox", name="Note (optional)").click()
    page.keyboard.type(note)

    # The browser itself refuses to store another byte.
    devtools = phone.context.new_cdp_session(page)
    devtools.send("Storage.overrideQuotaForOrigin", {"origin": ORIGIN, "quotaSize": 1})
    for _ in range(2):
        phone.button("Save reading").click()
        expect(phone.button("Saving…")).to_have_count(0, timeout=15_000)
        expect(said(page, "Not saved.").first).to_be_visible()
    expect(said(page, "Saved on this device")).to_have_count(0)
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
