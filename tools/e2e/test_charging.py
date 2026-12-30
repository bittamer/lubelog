"""Charging keeps its quantities when the browser reconnects."""

import re
from collections.abc import Callable

from phone import Phone, eventually, said
from playwright.sync_api import expect
from test_capture import KEPT, records
from test_vehicles import add_through_api, write


def test_offline_charging(new_owner: Callable[..., Phone]) -> None:
    phone = new_owner()
    page = phone.page
    add_through_api(phone, "Outlander", "car", "plug_in_hybrid")
    phone.open()
    expect(said(page, "No odometer reading yet")).to_be_visible(timeout=15_000)
    eventually(lambda: "drift_worker." in page.evaluate(KEPT))
    phone.context.set_offline(True)
    phone.button("Add").click()
    expect(page.get_by_role("button", name=re.compile("^Fuel"))).to_be_visible()
    page.get_by_role("button", name=re.compile("^Charging")).click()
    write(phone, "Power (kW)", "7.4")
    phone.button("Save charging session").click()
    expect(said(page, "Enter energy or")).to_be_visible()
    write(phone, "Energy delivered (kWh)", "18.5")
    write(phone, "Tariff per kWh", "1500")
    phone.button("Save charging session").click()
    expect(page.get_by_role("group", name="Saved on this device", exact=True).first).to_be_visible()
    phone.button("History").click()
    expect(said(page, "18.5 kWh").first).to_be_visible()
    phone.button("Add").click()
    page.get_by_role("button", name=re.compile("^Fuel")).click()
    phone.enter("Volume (L)", "12.5")
    phone.enter("Total (IDR)", "125000")
    phone.button("Save fuel").click()
    expect(said(page, "12.5 L").first).to_be_visible()
    page.reload()
    phone.ready()
    expect(said(page, "18.5 kWh").first).to_be_visible()
    expect(said(page, "12.5 L").first).to_be_visible()
    assert records(phone) == []
    phone.context.set_offline(False)
    eventually(lambda: len(records(phone)) == 2)
    by_type = {row["record_type"]: row for row in records(phone)}
    fuel, saved = by_type["fuel"], by_type["charging"]
    assert fuel["fuel"]["volume"] == "12.500000"
    assert fuel["total_amount"] == "125000.000"
    assert fuel["charging"] is saved["fuel"] is None
    assert saved["charging"]["energy_kwh"] == "18.500"
    assert saved["charging"]["power_kw"] == "7.400"
    assert saved["total_amount"] == "27750.000"
    assert saved["reading"] is None
    # Chromium reports the API calls made while the test disconnected the browser.
    phone.console[:] = [
        message
        for message in phone.console
        if "net::ERR_INTERNET_DISCONNECTED" not in message or "/api/v1/" not in message
    ]
