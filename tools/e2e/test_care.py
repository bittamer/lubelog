"""Reminders on a real phone browser: from Care and a note, done without a record, read offline."""

import re
from uuid import uuid4

import pytest
from phone import ORIGIN, eventually, said
from playwright.sync_api import expect
from test_capture import NewOwner, records
from test_offline import add_reading, kept_for_offline, reload_offline, write
from test_vehicles import add_through_api, garage_id


@pytest.mark.parametrize(("theme", "width"), [("dark", 393), ("light", 320)])
def test_reminders_from_start_to_done(new_owner: NewOwner, theme: str, width: int) -> None:
    phone = new_owner(theme, width)
    page = phone.page
    page.goto("about:blank")
    xsr = add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    add_reading(phone, xsr, "18742", "2026-12-14T05:00:00Z")
    note = {"client_id": str(uuid4()), "vehicle_id": xsr, "occurred_at": "2026-12-20T05:00:00Z"}
    write(phone, "POST", "records/notes/", data=note | {"notes": "Front brake squeals"})
    before = records(phone)

    def reminders() -> list[dict[str, object]]:
        path = f"/api/v1/garages/{garage_id(phone)}/reminders/"
        rows: list[dict[str, object]] = phone.fetch(path)["reminders"]
        return rows

    phone.open("/care")
    expect(said(page, "Nothing scheduled").first).to_be_visible(timeout=15_000)
    phone.button("Add reminder").click()
    phone.enter("What needs doing?", "Oil change")
    phone.enter("Due at odometer (optional) (km)", "18800")
    phone.button("Save reminder").click()
    expect(page).to_have_url(f"{ORIGIN}/care")
    due = page.get_by_role("button", name=re.compile(r"Oil change.*Due soon · 58\s*km left", re.S))
    expect(due).to_be_visible()

    # Planned work from a note. Back in History afterwards, where it began.
    phone.button("History").click()
    page.get_by_role("button", name=re.compile("Front brake squeals")).first.click()
    phone.button("Create reminder").click()
    page.get_by_role("textbox", name="What needs doing?").wait_for()
    phone.shot(f"care-note-{theme}")
    phone.button("Save reminder").click()
    eventually(lambda: len(reminders()) == 2)
    assert reminders()[1]["title"] == "Front brake squeals"
    page.go_back()
    phone.button("Care").click()
    expect(said(page, "Planned · 1").first).to_be_visible()

    due.click()
    page.get_by_role("button", name=re.compile("^Snooze")).click()
    page.get_by_role("button", name=re.compile("^In a week")).click()
    expect(said(page, "Snoozed until").first).to_be_visible()
    [oil, _] = reminders()
    assert oil["due_odometer"]["entered_value"] == "18800.0"  # type: ignore[index]
    phone.shot(f"care-reminder-{theme}")
    page.go_back()
    expect(page).to_have_url(f"{ORIGIN}/care")
    phone.shot(f"care-{theme}")

    # The list opens again without the server. A change needs it, says so and leaves all as it was.
    kept_for_offline(phone)
    reload_offline(phone)
    expect(due).to_be_visible()
    due.click()
    phone.button("Mark done").click()
    phone.button("Mark done").click()
    expect(said(page, "needs a connection").first).to_be_visible(timeout=20_000)
    phone.shot(f"care-offline-{theme}")
    phone.context.set_offline(False)
    assert len(reminders()) == 2
    phone.button("Mark done").click()
    expect(page).to_have_url(f"{ORIGIN}/care", timeout=20_000)
    expect(due).to_have_count(0)
    assert [row["title"] for row in reminders()] == ["Front brake squeals"]
    assert records(phone) == before
    phone.console.clear()  # Requests made offline.
