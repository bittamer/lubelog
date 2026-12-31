"""A familiar fill-up on a phone, from Add through offline restart and replay."""

import sys
import time

import pytest
from phone import eventually, pending, said
from playwright.sync_api import Route, expect
from test_capture import KEPT, NewOwner, records
from test_vehicles import add_through_api


@pytest.mark.parametrize("theme", ["light", "dark"])
def test_fuel(new_owner: NewOwner, theme: str, capfd: pytest.CaptureFixture[str]) -> None:
    phone = new_owner(theme, width=360, intercepts=True)
    add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    phone.open("/")
    page = phone.page
    expect(said(page, "No odometer reading yet")).to_be_visible(timeout=15_000)
    eventually(lambda: "main.dart" in page.evaluate(KEPT))
    phone.context.set_offline(True)
    started = time.monotonic()
    phone.button("Add").click()
    page.get_by_role("button", name="Fuel A full or partial fill-up").click()
    phone.enter("Total (IDR)", "250000")
    if theme == "dark":
        phone.enter("Volume (L)", "25")
        phone.enter("Odometer (optional) (km)", "18742")
    phone.button("Save fuel").click()
    expect(page.get_by_role("group", name="Saved on this device", exact=True).first).to_be_visible()
    elapsed = round((time.monotonic() - started) * 1000)
    with capfd.disabled():
        print(f"\nFuel {theme} from Add to saved in {elapsed} ms of 10000", file=sys.stderr)
    assert elapsed <= 10_000
    phone.button("History").click()
    expect(said(page, "250,000").first).to_be_visible()
    page.reload()
    phone.ready()
    expect(said(page, "250,000").first).to_be_visible(timeout=15_000)
    expect(pending(page).first).to_be_visible()
    assert not records(phone)
    phone.context.set_offline(False)
    eventually(lambda: len(records(phone)) == 1)
    expect(pending(page)).to_have_count(0, timeout=15_000)
    [saved] = records(phone)
    assert saved["record_type"] == "fuel"
    assert saved["total_amount"] == "250000.000"
    assert saved["fuel"]["fill"] == "unknown"
    if theme == "dark":
        assert saved["fuel"]["unit_price"] == "10000.000000"
        assert saved["reading"]["entered_value"] == "18742.0"
    else:
        assert saved["fuel"]["volume"] is saved["reading"] is None
    phone.shot(f"fuel-history-{theme}")
    phone.button("Add").click()
    page.get_by_role("button", name="Fuel A full or partial fill-up").click()
    expect(phone.button("Save fuel")).to_be_visible()
    phone.shot(f"fuel-form-{theme}")
    if theme == "light":
        answers: list[tuple[str, int]] = []

        def interrupt(route: Route) -> None:
            response = route.fetch()
            answers.append((route.request.post_data_json["client_id"], response.status))
            if len(answers) == 1:
                route.abort("connectionreset")
            else:
                route.fulfill(response=response)

        page.route("**/api/v1/garages/*/records/fuel/", interrupt)
        phone.enter("Volume (L)", "3.125")
        phone.button("Save fuel").click()
        expect(pending(page).first).to_be_visible()
        expect(pending(page)).to_have_count(0, timeout=20_000)
        [volume, original] = records(phone)
        assert original == saved
        assert volume["fuel"]["volume"] == "3.125000"
        assert volume["total_amount"] is None
        assert answers == [(volume["client_id"], 201), (volume["client_id"], 200)]
    phone.console.clear()  # Deliberately disconnected.
