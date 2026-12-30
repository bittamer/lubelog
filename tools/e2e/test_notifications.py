"""What people choose to hear about, the count on Care and the odometer prompt. Delivery itself has
tests against a fake server in backend/tests/test_notifications.py."""

import re
from datetime import UTC, date, datetime, timedelta
from uuid import uuid4

import pytest
from phone import ORIGIN, eventually, said
from playwright.sync_api import Locator, expect
from test_capture import NewOwner
from test_offline import add_reading, kept_for_offline, reload_offline, write
from test_vehicles import add_through_api

PREFERENCES = "/api/v1/notifications/preferences/"


@pytest.mark.parametrize(("theme", "width"), [("dark", 393), ("light", 320)])
def test_the_count_follows_the_choices_and_works_offline(
    new_owner: NewOwner, theme: str, width: int
) -> None:
    phone = new_owner(theme, width)
    page = phone.page
    page.goto("about:blank")
    avanza = add_through_api(phone, "Avanza", "car", "combustion")
    xsr = add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    add_reading(phone, xsr, "18742", datetime.now(UTC).isoformat())
    late = (date.today() - timedelta(days=7)).isoformat()
    for vehicle, title in ((avanza, "Renew registration"), (xsr, "Oil change")):
        data = {"client_id": str(uuid4()), "vehicle_id": vehicle, "title": title, "due_date": late}
        write(phone, "POST", "reminders/", data=data)

    def tick(name: str) -> Locator:
        return page.get_by_role("checkbox", name=re.compile(f"^{name}"))

    phone.open("/")
    expect(phone.care(2)).to_be_visible(timeout=15_000)
    phone.button("Settings").click()
    page.get_by_role("button", name=re.compile("^Notifications")).click()
    expect(page).to_have_url(f"{ORIGIN}/settings/notifications")
    # Off until chosen, and not offered because this installation has no ntfy server.
    expect(said(page, "doesn’t send messages now").first).to_be_visible(timeout=15_000)
    chosen = phone.fetch(PREFERENCES)
    assert (chosen["ntfy_enabled"], chosen["odometer_days"]) == (False, None)

    phone.button("Only chosen").click()
    tick("Avanza").click()
    expect(phone.care(1)).to_be_visible(timeout=15_000)
    phone.shot(f"notifications-{theme}")
    assert phone.fetch(PREFERENCES)["vehicle_ids"] == [xsr]

    # The browser's own time zone reaches the server, and the prompt goes on and off again.
    phone.button("30").click()
    eventually(lambda: phone.fetch(PREFERENCES)["odometer_days"] == 30)
    zone = page.evaluate("Intl.DateTimeFormat().resolvedOptions().timeZone")
    assert phone.fetch(PREFERENCES)["time_zone"] == zone
    phone.button("Off").click()
    eventually(lambda: phone.fetch(PREFERENCES)["odometer_from"] is None)

    # Back leads to Settings. Without the server the choice still holds.
    page.go_back()
    expect(page).to_have_url(f"{ORIGIN}/settings")
    kept_for_offline(phone)
    reload_offline(phone)
    expect(phone.care(1)).to_be_visible(timeout=15_000)
    phone.context.set_offline(False)

    page.get_by_role("button", name=re.compile("^Notifications")).click()
    tick("Count on Care").click()
    expect(phone.care(0)).to_be_visible(timeout=15_000)
    phone.console.clear()  # Requests made offline.
