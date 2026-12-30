"""A basic visit under the capture time budget on a phone-sized browser."""

import re
import sys
import time

import pytest
from phone import HOME, ORIGIN, eventually, pending, said
from playwright.sync_api import expect
from test_capture import KEPT, NewOwner, records
from test_vehicles import add_through_api


@pytest.mark.parametrize("theme", ["light", "dark"])
def test_maintenance_oil_change(
    new_owner: NewOwner, capfd: pytest.CaptureFixture[str], theme: str
) -> None:
    phone = new_owner(theme)
    add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    phone.open("/")
    page = phone.page
    expect(said(page, "No odometer reading yet")).to_be_visible(timeout=15_000)
    started = time.monotonic()
    phone.button("Add").click()
    page.get_by_role("button", name="Maintenance Service, repair or upgrade").click()
    phone.button("Oil change").click()
    phone.enter("Total (IDR)", "125000")
    phone.button("Save visit").click()
    expect(page.get_by_role("group", name="Saved").first).to_be_visible()
    elapsed = round((time.monotonic() - started) * 1000)
    with capfd.disabled():
        print(f"\nOil change ({theme}) from Add to saved in {elapsed} ms of 15000", file=sys.stderr)
    assert elapsed <= 15_000
    eventually(lambda: len(records(phone)) == 1)
    [visit] = records(phone)
    assert visit["description"] == "Oil change"
    assert visit["total_amount"] == "125000.000"
    assert visit["maintenance"]["category"] == "service"
    assert visit["reading"] is None

    if theme == "light":
        expect(page).to_have_url(HOME)
        expect(said(page, "No odometer reading yet")).to_be_visible()
        expect(said(page, "Nothing logged yet")).to_have_count(0)
        spending = page.get_by_role("button", name="Recorded spending")
        expect(spending).to_have_accessible_name(re.compile("125,000"))
        spending.click()
        expect(page).to_have_url(ORIGIN + "/stats")
        expect(said(page, "This month").first).to_be_visible()
        expect(said(page, "125,000").first).to_be_visible()
        page.go_back()
        expect(page).to_have_url(HOME)
        expect(spending).to_be_visible()
        return
    # A second, free visit with a reading survives an offline restart.
    eventually(lambda: all(name in page.evaluate(KEPT) for name in ("sqlite3.", "drift_worker.")))
    phone.context.set_offline(True)
    phone.button("Add").click()
    page.get_by_role("button", name="Maintenance Service, repair or upgrade").click()
    phone.button("Chain service").click()
    phone.enter("Total (IDR)", "0")
    phone.enter("Odometer (optional) (km)", "18742")
    phone.button("Save visit").click()
    expect(page.get_by_role("group", name="Saved on this device", exact=True).first).to_be_visible()
    phone.button("History").click()
    expect(said(page, "Chain service").first).to_be_visible()
    page.reload()
    phone.ready()
    expect(said(page, "Chain service").first).to_be_visible()
    expect(pending(page).first).to_be_visible()
    assert len(records(phone)) == 1
    phone.context.set_offline(False)
    eventually(lambda: len(records(phone)) == 2)
    [second, first] = records(phone)
    assert first == visit
    assert second["total_amount"] == "0.000"
    assert second["reading"]["entered_value"] == "18742.0"
    phone.console.clear()  # Requests made offline.
