"""What Home and the vehicle selector say about due work, and the way from there to Care."""

import re
from datetime import UTC, date, datetime, timedelta
from uuid import uuid4

import pytest
from phone import HOME, ORIGIN, eventually, said
from playwright.sync_api import Locator, expect
from test_capture import NewOwner
from test_offline import add_reading, kept_for_offline, reload_offline, write
from test_vehicles import add_through_api


@pytest.mark.parametrize(("theme", "width"), [("dark", 393), ("light", 320)])
def test_urgent_work_leads_from_home_to_care(new_owner: NewOwner, theme: str, width: int) -> None:
    phone = new_owner(theme, width)
    page = phone.page
    page.goto("about:blank")
    avanza = add_through_api(phone, "Avanza", "car", "combustion")
    xsr = add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    add_reading(phone, xsr, "18742", (datetime.now(UTC) - timedelta(days=45)).isoformat())

    def remind(vehicle: str, title: str, **due: object) -> None:
        data = {"client_id": str(uuid4()), "vehicle_id": vehicle, "title": title} | due
        write(phone, "POST", "reminders/", data=data)

    remind(avanza, "Renew registration", due_date=(date.today() - timedelta(days=7)).isoformat())
    remind(
        xsr,
        "Oil change",
        due_odometer={
            "entered_value": "18800",
            "entered_unit": "km",
            "set_at": datetime.now(UTC).isoformat(),
        },
        repeat={"distance": {"entered_value": "5000", "entered_unit": "km"}},
    )

    def cue(*parts: str) -> Locator:
        """One button with all of it in its name."""
        return page.get_by_role("button", name=re.compile(".*".join(parts), re.S))

    phone.open("/")
    first = cue("Renew registration", r"Overdue · \d days ago", "Avanza", "1 more needs attention")
    expect(first).to_be_visible(timeout=15_000)
    expect(first).to_have_accessible_description("Opens Care")
    phone.shot(f"cue-overview-{theme}")
    first.click()
    expect(page).to_have_url(f"{ORIGIN}/care")
    expect(said(page, "Needs attention · 2").first).to_be_visible()
    page.go_back()
    expect(page).to_have_url(HOME)

    # The selector names each vehicle's work and leads straight to it.
    phone.button("All vehicles").click()
    expect(said(page, "2 active · 2 need attention").first).to_be_visible()
    phone.shot(f"cue-selector-{theme}")
    cue("Oil change", r"Due soon · 58\s*km left", "Reading 45 days old").click()
    expect(page).to_have_url(f"{ORIGIN}/care")
    expect(said(page, "Needs attention · 1").first).to_be_visible()

    # Back passes over the sheet to the vehicle's dashboard, where the schedule has the dial.
    page.go_back()
    expect(page).to_have_url(HOME)
    dial = cue("Oil change", r"58\s*km left", r"Every 5,000\s*km", "Reading 45 days old")
    expect(dial).to_be_visible()
    phone.shot(f"cue-vehicle-{theme}")

    # Known without the server as well.
    kept_for_offline(phone)
    reload_offline(phone)
    expect(first).to_be_visible(timeout=15_000)
    phone.context.set_offline(False)

    # Snoozing it in Care quiets Home, and the next one takes its place.
    first.click()
    page.get_by_role("button", name=re.compile("^Renew registration")).click()
    page.get_by_role("button", name=re.compile("^Snooze")).click()
    page.get_by_role("button", name=re.compile("^In a week")).click()
    expect(said(page, "Snoozed until").first).to_be_visible(timeout=20_000)
    phone.open("/")
    expect(cue("Oil change", "XSR 155")).to_be_visible(timeout=15_000)
    expect(first).to_have_count(0)

    # An archived vehicle raises nothing. One active vehicle is left, with nothing to measure.
    write(phone, "POST", f"vehicles/{xsr}/archive/")
    phone.open("/")
    expect(said(page, "Nothing logged yet").first).to_be_visible(timeout=15_000)
    eventually(lambda: cue("Oil change").count() + cue("Renew registration").count() == 0)
    phone.console.clear()  # Requests made offline.
