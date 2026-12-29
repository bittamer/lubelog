"""Move around the signed-in app: destinations, sheets, Back, Settings, install and offline."""

import re

import pytest
from phone import HOME, ORIGIN, SIGN_IN, NewPhone, Phone, eventually
from playwright.sync_api import expect

PAGES = {
    "Home": ("/", "No vehicles yet"),
    "History": ("/history", "Nothing logged yet"),
    "Care": ("/care", "Nothing scheduled"),
    "Stats": ("/stats", "Nothing to chart yet"),
}


def at(phone: Phone, path: str) -> None:
    expect(phone.page).to_have_url(ORIGIN + path)


@pytest.mark.parametrize(
    ("theme", "width", "height"),
    [("dark", 393, 852), ("light", 393, 852), ("dark", 1180, 800), ("light", 834, 1112)],
)
def test_an_owner_moves_around_and_reads_about(
    new_phone: NewPhone, theme: str, width: int, height: int
) -> None:
    phone = new_phone(theme, width, height)
    page = phone.page
    phone.open("/")
    phone.sign_in()
    for name, (path, text) in PAGES.items():
        phone.button(name).click()
        at(phone, path)
        expect(page.get_by_text(text)).to_be_visible()
        phone.button("Add").click()
        at(phone, f"{path.rstrip('/')}/add")
        expect(page.get_by_role("heading", name="Add a record")).to_be_visible()
        if name == "Home":
            expect(page.get_by_text("Every record belongs to a vehicle")).to_be_visible()
            phone.shot(f"add-{theme}-{width}")
        page.go_back()
        at(phone, path)
        expect(page.get_by_role("heading", name="Add a record")).to_have_count(0)
        expect(page.get_by_text(text)).to_be_visible()
        phone.shot(f"{name.lower()}-{theme}-{width}")

    phone.button("All vehicles").click()
    expect(page.get_by_role("heading", name="Choose a vehicle")).to_be_visible()
    page.go_back()
    at(phone, "/stats")

    phone.button("Settings").click()
    page.get_by_role("button", name=re.compile("^About Odometrix")).click()
    at(phone, "/settings/about")
    expect(page.get_by_text("rewrite of LubeLogger, originally developed by")).to_be_visible()
    expect(page.get_by_text("Copyright (c) 2024 Hargata Softworks")).to_be_visible()
    expect(page.get_by_text("Permission is hereby granted, free of charge")).to_be_visible()
    phone.shot(f"about-{theme}-{width}")
    page.go_back()
    at(phone, "/settings")
    phone.button("Sign out").click()
    expect(page).to_have_url(SIGN_IN)


def test_closing_a_sheet_leaves_no_trace_in_the_history(new_phone: NewPhone) -> None:
    phone = new_phone()
    page = phone.page
    page.goto("about:blank")
    phone.open("/")
    phone.sign_in()
    phone.button("Care").click()
    at(phone, "/care")
    phone.button("Add").click()
    at(phone, "/care/add")
    phone.button("Close").last.click()
    at(phone, "/care")
    page.go_back()
    expect(page).to_have_url(HOME)
    expect(page.get_by_text("No vehicles yet")).to_be_visible()
    page.go_back()
    assert page.url == "about:blank"


def test_a_reloaded_sheet_still_closes_onto_its_page(new_phone: NewPhone) -> None:
    phone = new_phone()
    phone.open("/")
    phone.sign_in()
    phone.button("Stats").click()
    phone.button("Add").click()
    at(phone, "/stats/add")
    phone.page.reload()
    phone.ready()
    phone.button("Close").last.click()
    at(phone, "/stats")
    expect(phone.page.get_by_text("Nothing to chart yet")).to_be_visible()


def test_language_and_units_survive_a_reload(new_phone: NewPhone) -> None:
    phone = new_phone("light", 280)
    page = phone.page
    phone.open("/")
    phone.sign_in()
    phone.button("Settings").click()
    phone.button("Bahasa Indonesia").click()
    phone.button("mi").click()
    expect(page.get_by_text("Rp\u00a03.064.000")).to_be_visible()
    page.reload()
    phone.ready()
    expect(page.get_by_role("heading", name="Pengaturan")).to_be_visible()
    expect(page.get_by_text("11.646\u00a0mi")).to_be_visible()
    assert page.evaluate("document.documentElement.lang") == "id"
    phone.shot("settings-id-280")


def test_an_indonesian_phone_starts_in_indonesian(new_phone: NewPhone) -> None:
    phone = new_phone(locale="id-ID")
    phone.open("/")
    expect(phone.button("Masuk")).to_be_visible()


def test_reduced_motion_opens_and_closes_sheets(new_phone: NewPhone) -> None:
    phone = new_phone(reduced_motion="reduce")
    phone.open("/")
    phone.sign_in()
    phone.button("Add").click()
    expect(phone.page.get_by_role("heading", name="Add a record")).to_be_visible()
    phone.page.go_back()
    expect(phone.page.get_by_role("heading", name="Add a record")).to_have_count(0)


KEPT = """async () => {
  const files = [];
  for (const key of await caches.keys())
    for (const request of await (await caches.open(key)).keys()) files.push(request.url);
  return files;
}"""


@pytest.mark.parametrize("renderer", ["", "?renderer=canvaskit"])
def test_the_app_installs_and_opens_offline(new_phone: NewPhone, renderer: str) -> None:
    phone = new_phone()
    page = phone.page
    phone.open("/" + renderer)
    phone.sign_in()

    devtools = phone.context.new_cdp_session(page)
    manifest = devtools.send("Page.getAppManifest")
    assert manifest["url"] == f"{ORIGIN}/manifest.json"
    assert manifest["errors"] == []
    problems = devtools.send("Page.getInstallabilityErrors")["installabilityErrors"]
    # Test contexts are private windows, which never install anything.
    assert [p["errorId"] for p in problems if p["errorId"] != "in-incognito"] == []

    mine, other = (
        ("canvaskit.wasm", "skwasm.wasm") if renderer else ("skwasm.wasm", "canvaskit.wasm")
    )

    def kept_for_offline() -> bool:
        files = " ".join(page.evaluate(KEPT))
        return mine in files and "main.dart" in files

    eventually(kept_for_offline)
    kept = page.evaluate(KEPT)
    assert not any(file.endswith(other) for file in kept), "only this browser's renderer is kept"
    assert not any("/api/" in file for file in kept)

    phone.button("History").click()
    expect(page.get_by_text("Nothing logged yet")).to_be_visible()

    phone.context.set_offline(True)
    [worker] = phone.context.service_workers
    assert worker.evaluate("fetch('/api/v1/health/').then(() => true, () => false)") is False
    page.goto(f"{ORIGIN}/history{renderer}")
    phone.ready()
    # The garage really is empty, and this device knows that from its last sync.
    expect(page.get_by_text("Nothing logged yet")).to_be_visible()
    expect(phone.button("Sync: can’t reach Odometrix")).to_be_visible()
    assert page.evaluate("crossOriginIsolated") is True
    phone.shot("offline")
    phone.context.set_offline(False)
    expect(phone.button("Sync: can’t reach Odometrix")).to_have_count(0, timeout=20_000)
    expect(page.get_by_text("Nothing logged yet")).to_be_visible()
    phone.console.clear()  # The failed requests are this test's own doing.
