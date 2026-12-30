"""Personal garage settings, currency locking, preferences, documents and safe cache clearing."""

import re

from phone import ORIGIN, eventually, said
from playwright.sync_api import expect
from test_capture import NewOwner, records
from test_vehicles import add_through_api, garage_id


def test_garage_settings_currency_lock_documents_and_cache(new_owner: NewOwner) -> None:
    phone = new_owner("dark", width=360)
    avanza = add_through_api(phone, "Avanza", "car", "combustion")
    phone.open("/")
    page = phone.page
    expect(said(page, "No odometer reading yet")).to_be_visible(timeout=15_000)

    # Open Settings from the header and update garage name and currency before any monetary record.
    phone.button("Settings").click()
    page.get_by_role("button", name=re.compile("^Your garage")).click()
    phone.enter("Garage name", "Rumah Wulandari")
    phone.button("SGD").click()
    phone.button("Save changes").click()

    expect(said(page, "Rumah Wulandari · SGD")).to_be_visible(timeout=15_000)
    expect(said(page, "SGD").first).to_be_visible()
    phone.shot("settings-garage-updated")

    # Change theme and distance unit; verify persistence across reload.
    phone.button("Light").click()
    phone.button("mi").click()
    page.reload()
    phone.ready()
    expect(said(page, "Rumah Wulandari · SGD")).to_be_visible(timeout=15_000)
    expect(said(page, "11,646\u00a0mi")).to_be_visible()

    # Reach vehicle documents directly from Settings.
    page.get_by_role("button", name=re.compile("^Documents")).click()
    expect(said(page, "Avanza").first).to_be_visible(timeout=15_000)
    expect(said(page, "Registration, insurance")).to_be_visible()

    # Save an expense in SGD -> locks the garage currency.
    phone.button("Add").click()
    page.get_by_role("button", name="Expense").click()
    phone.enter("Amount (SGD)", "15")
    phone.button("Save expense").click()
    eventually(lambda: len(records(phone)) == 1)
    assert records(phone)[0]["currency"] == "SGD"

    # Reopen Settings -> Your garage: currency is now locked with explanation; renaming still works.
    phone.button("Settings").click()
    expect(said(page, "Rumah Wulandari · SGD · Locked")).to_be_visible(timeout=15_000)
    page.get_by_role("button", name=re.compile("^Your garage")).click()
    expect(said(page, "Currency is locked to SGD")).to_be_visible()
    phone.shot("garage-settings-locked")

    # Verify API also refuses changing the locked currency while keeping recorded amounts intact.
    token = phone.context.request.get(f"{ORIGIN}/api/v1/auth/session/").json()["csrf_token"]
    refused = phone.context.request.patch(
        f"{ORIGIN}/api/v1/garages/{garage_id(phone)}/",
        headers={"X-CSRFToken": token},
        data={"currency": "USD"},
    )
    assert refused.status == 409
    assert refused.json()["code"] == "currency_locked"

    phone.enter("Garage name", "Garasi Utama")
    phone.button("Save changes").click()
    expect(said(page, "Garasi Utama · SGD · Locked")).to_be_visible(timeout=15_000)

    # Start an unsaved draft, then clear cached data via Sync and storage; draft survives.
    phone.button("Add").click()
    page.get_by_role("button", name="Expense").click()
    phone.enter("Amount (SGD)", "7")
    phone.enter("Custom label (optional)", "Airport")
    page.go_back()
    page.get_by_role("button", name=re.compile("^Sync and storage")).click()
    phone.button("Clear cached data").click()
    expect(said(page, "Cached data cleared")).to_be_visible(timeout=15_000)
    page.go_back()

    # Reopen Expense -> draft survived cache clearing and recorded expense stays SGD on server.
    phone.button("Add").click()
    page.get_by_role("button", name="Expense").click()
    expect(said(page, "These are your unsaved changes")).to_be_visible(timeout=15_000)
    assert records(phone)[0]["vehicle_id"] == avanza
    assert records(phone)[0]["currency"] == "SGD"
