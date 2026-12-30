"""Repeating work on a real phone browser: from a visit just logged, a past one and Care."""

import re
from uuid import uuid4

import pytest
from phone import HOME, ORIGIN, eventually, said
from playwright.sync_api import expect
from test_capture import NewOwner, records
from test_offline import add_reading, kept_for_offline, reload_offline, write
from test_vehicles import add_through_api, garage_id


@pytest.mark.parametrize(("theme", "width"), [("dark", 393), ("light", 320)])
def test_schedules_from_a_visit_and_from_care(new_owner: NewOwner, theme: str, width: int) -> None:
    phone = new_owner(theme, width)
    page = phone.page
    page.goto("about:blank")
    xsr = add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    add_reading(phone, xsr, "19600", "2026-12-20T05:00:00Z")
    past = {"client_id": str(uuid4()), "vehicle_id": xsr, "occurred_at": "2026-11-02T05:00:00Z"}
    work = {"description": "Chain service", "maintenance": {"category": "service"}}
    write(phone, "POST", "records/maintenance/", data=past | work)

    def reminders() -> list[dict[str, object]]:
        path = f"/api/v1/garages/{garage_id(phone)}/reminders/"
        rows: list[dict[str, object]] = phone.fetch(path)["reminders"]
        return rows

    # Logging a visit leads on to its schedule, and back to where it began.
    phone.open("/")
    phone.button("Add").click()
    page.get_by_role("button", name="Maintenance Service, repair or upgrade").click()
    phone.button("Oil change").click()
    phone.enter("Odometer (optional) (km)", "19700")
    page.get_by_role("checkbox", name=re.compile("^Schedule the next one")).click()
    phone.button("Save visit").click()
    expect(said(page, "Visit saved").first).to_be_visible(timeout=15_000)
    eventually(lambda: len(records(phone)) == 3)
    phone.enter("Repeat by time (optional)", "12")
    phone.enter("Repeat by distance (optional) (km)", "5000")
    expect(said(page, re.compile(r"24,700\s*km or")).first).to_be_visible()
    phone.shot(f"schedule-visit-{theme}")
    phone.button("Save reminder").click()
    expect(page).to_have_url(HOME)
    [oil] = reminders()
    assert oil["repeat"]["period"] == "month"  # type: ignore[index]
    assert oil["due_odometer"]["entered_value"] == "24700.0"  # type: ignore[index]

    # A past visit without a reading. The distance waits instead of borrowing a nearby one.
    phone.button("History").click()
    page.get_by_role("button", name=re.compile("Chain service")).first.click()
    phone.button("Schedule next time").click()
    phone.enter("Repeat by distance (optional) (km)", "1000")
    expect(said(page, "The distance counts once you add").first).to_be_visible()
    phone.button("Save reminder").click()
    eventually(lambda: len(reminders()) == 2)
    assert reminders()[1]["due_odometer"] is None
    page.go_back()
    phone.button("Care").click()
    chain = page.get_by_role("button", name=re.compile(r"Chain service.*Needs last reading", re.S))
    expect(chain).to_be_visible()

    # The number follows, and is due soon a tenth of the interval ahead.
    chain.click()
    page.get_by_role("button", name=re.compile("^Reschedule")).click()
    phone.enter("Next due at odometer (optional) (km)", "19800")
    phone.button("Save changes").click()
    expect(said(page, re.compile(r"Due soon · 100\s*km left")).first).to_be_visible()

    # Pausing keeps the target.
    page.get_by_role("button", name=re.compile("^Pause")).click()
    expect(phone.button("Resume")).to_be_visible(timeout=15_000)
    phone.shot(f"schedule-paused-{theme}")
    page.go_back()
    expect(page).to_have_url(f"{ORIGIN}/care")
    expect(said(page, "Paused · 1").first).to_be_visible()
    assert reminders()[1]["due_odometer"]["entered_value"] == "19800.0"  # type: ignore[index]
    phone.shot(f"schedules-{theme}")

    # Everything opens again without the server. Resuming needs it and says so.
    kept_for_offline(phone)
    reload_offline(phone)
    expect(said(page, "Paused · 1").first).to_be_visible()
    page.get_by_role("button", name=re.compile("Chain service")).click()
    phone.button("Resume").click()
    expect(said(page, "needs a connection").first).to_be_visible(timeout=20_000)
    phone.context.set_offline(False)
    phone.button("Resume").click()
    # Its label changes while it is still being saved, so the server says when it is done.
    eventually(lambda: reminders()[1]["repeat"]["paused_at"] is None)  # type: ignore[index]
    expect(page.get_by_role("button", name=re.compile("^Pause"))).to_be_visible()
    assert len(records(phone)) == 3
    phone.console.clear()  # Requests made offline.
