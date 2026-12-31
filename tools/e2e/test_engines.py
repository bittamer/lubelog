"""One owner in another browser engine, while the server really goes away. Alone on its server:
ODX_BROWSER=firefox tools/e2e.sh --no-build -n 0 tools/e2e/test_engines.py"""

import os
import re
import time
from collections.abc import Iterator

import pytest
from phone import HOME, ORIGIN, compose, said
from playwright.sync_api import expect
from test_attachments import attached, choose, png
from test_capture import NewOwner, drums, log, records
from test_offline import kept_for_offline
from test_vehicles import fill_form

# Other tests need the server that this one stops.
pytestmark = pytest.mark.skipif("ODX_BROWSER" not in os.environ, reason="only for another engine")


@pytest.fixture
def server() -> Iterator[None]:
    yield
    compose("up", "--detach", "--wait", "web")


@pytest.mark.parametrize(("width", "height"), [(393, 852), (834, 1112), (1280, 800)])
def test_records_outlive_an_outage(
    new_owner: NewOwner,
    server: None,
    width: int,
    height: int,
    capfd: pytest.CaptureFixture[str],
) -> None:
    phone = new_owner("dark" if width < 500 else "light", width, height)
    page = phone.page
    assert page.evaluate("crossOriginIsolated") is True
    phone.button("Add vehicle").click()
    fill_form(phone, "XSR 155", "Motorcycle", "Combustion")
    phone.button("Save vehicle").click()
    expect(page).to_have_url(HOME)
    kept_for_offline(phone)

    compose("stop", "--timeout", "2", "web")
    log(phone, "18742")
    expect(drums(phone, "18,742")).to_be_visible()
    page.goto(ORIGIN + "/history")
    started = time.monotonic()
    phone.ready()
    expect(said(page, "18,742\u00a0km").first).to_be_visible(timeout=30_000)
    launched = time.monotonic() - started
    expect(phone.button("Sync: 1 waiting")).to_be_visible()
    phone.button("Add").click()
    page.get_by_role("button", name="Expense").click()
    phone.enter("Amount (IDR)", "5000")
    choose(phone, [("nota.png", png(600, 1200))])
    phone.button("Save expense").click()
    expect(page.get_by_role("button", name=re.compile("5,000")).first).to_be_visible()
    phone.shot(f"engine-{os.environ['ODX_BROWSER']}-{width}")

    compose("up", "--detach", "--no-deps", "--wait", "web")
    page.evaluate("dispatchEvent(new Event('online'))")
    expect(page.get_by_role("button", name=re.compile("^Sync:"))).to_have_count(0, timeout=90_000)
    assert sorted(row["record_type"] for row in records(phone)) == ["expense", "reading"]
    assert len(attached(phone)) == 1
    with capfd.disabled():
        print(f"\n{os.environ['ODX_BROWSER']} {width}: offline launch in {launched:.1f}s")
    phone.console.clear()  # Everything that failed while the server was away.
