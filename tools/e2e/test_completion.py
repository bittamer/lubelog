"""Finishing work and paying a renewal from Care on a real phone browser, offline and on."""

import re
from datetime import UTC, datetime, timedelta
from typing import Any
from uuid import uuid4

import pytest
from phone import HOME, ORIGIN, eventually, said
from playwright.sync_api import Route, expect
from test_capture import NewOwner, records
from test_offline import add_reading, kept_for_offline, reload_offline, write
from test_vehicles import add_through_api, garage_id

CARE = f"{ORIGIN}/care"
VISITS = "**/api/v1/garages/*/records/maintenance/"


@pytest.mark.parametrize(("theme", "width"), [("dark", 393), ("light", 320)])
def test_work_and_a_renewal_complete_once(new_owner: NewOwner, theme: str, width: int) -> None:
    phone = new_owner(theme, width)
    page = phone.page
    page.goto("about:blank")
    xsr = add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    now = datetime.now(UTC)
    add_reading(phone, xsr, "19480", (now - timedelta(days=1)).isoformat())
    far = {"distance": {"entered_value": "5000", "entered_unit": "km"}}
    target = {"entered_value": "20000", "entered_unit": "km"}
    renewal = (now + timedelta(days=17)).date().isoformat()
    paid = {"category": "insurance", "total_amount": "1250000", "currency": "IDR"}
    for body in (
        {"title": "Oil change", "due_odometer": target, "repeat": far},
        {
            "title": "Pay insurance",
            "due_date": renewal,
            "repeat": {"every": 1, "period": "year"},
            "payment": paid,
        },
    ):
        ids = {"client_id": str(uuid4()), "vehicle_id": xsr}
        write(phone, "POST", "reminders/", data=ids | body)

    def reminders() -> dict[str, dict[str, Any]]:
        rows = phone.fetch(f"/api/v1/garages/{garage_id(phone)}/reminders/")["reminders"]
        return {row["title"]: row for row in rows}

    assert reminders()["Pay insurance"]["repeat"]["fixed"]
    online: list[bool] = []
    sent: list[int] = []

    def lose_the_first_answer(route: Route) -> None:
        if not online:  # Fetching here would reach the server although the phone is offline.
            route.abort("internetdisconnected")
            return
        answer = route.fetch()  # The server has committed by the time this returns.
        sent.append(answer.status)
        if len(sent) == 1:
            route.abort("connectionreset")
        else:
            route.fulfill(response=answer)

    # Playwright hangs when it starts to intercept after an offline reload.
    page.route(VISITS, lose_the_first_answer)
    phone.open("/")
    expect(phone.button("Add")).to_be_visible(timeout=30_000)
    kept_for_offline(phone)
    phone.button("Care").click()

    # Done without a connection and without a reading. The one from yesterday does not stand in.
    phone.context.set_offline(True)
    page.get_by_role("button", name=re.compile("Oil change")).click()
    phone.shot(f"complete-sheet-{theme}")
    phone.button("Log this work").click()
    done = page.get_by_role("checkbox", name=re.compile("^Oil change"))
    expect(done).to_be_checked()
    phone.shot(f"complete-visit-{theme}")
    phone.button("Save visit").click()
    expect(page).to_have_url(CARE)
    oil = page.get_by_role("button", name=re.compile("Oil change.*Needs last reading", re.S))
    expect(oil).to_be_visible()
    expect(said(page, "Not synced yet").first).to_be_visible()
    phone.shot(f"complete-waiting-{theme}")

    # It survives a restart, and its reading can follow while it still waits.
    reload_offline(phone)
    expect(oil).to_be_visible(timeout=30_000)
    oil.click()
    page.get_by_role("button", name=re.compile("^Add last reading")).click()
    phone.enter("Odometer (optional) (km)", "19500")
    phone.button("Save changes").click()
    expect(said(page, re.compile(r"24,500\s*km")).first).to_be_visible(timeout=15_000)
    page.go_back()
    expect(page).to_have_url(CARE)
    expect(page.get_by_role("button", name=re.compile(r"Oil change.*24,500", re.S))).to_be_visible()

    # The first answer gets lost. The retry finds everything done.
    online.append(True)
    phone.context.set_offline(False)
    expect(said(page, "Not synced yet")).to_have_count(0, timeout=60_000)
    assert sent == [201, 200]
    assert len(records(phone)) == 2
    assert reminders()["Oil change"]["due_odometer"]["entered_value"] == "24500.0"
    assert len(reminders()) == 2

    # Paid early, the renewal keeps its day. Only the saved payment is spending.
    assert all(record["total_amount"] is None for record in records(phone))
    page.get_by_role("button", name=re.compile("Pay insurance")).click()
    phone.button("Log this payment").click()
    amount = page.get_by_role("textbox", name="Amount (IDR)")
    amount.click()  # Flutter fills in a field once it has the focus.
    expect(amount).to_have_value("1,250,000")
    expect(page.get_by_role("checkbox", name=re.compile("^Pay insurance"))).to_be_checked()
    phone.enter("Amount (IDR)", "1300000")
    phone.shot(f"complete-expense-{theme}")
    phone.button("Save expense").click()
    expect(page).to_have_url(CARE)
    eventually(lambda: reminders()["Pay insurance"]["due_date"][:4] == str(int(renewal[:4]) + 1))
    assert reminders()["Pay insurance"]["due_date"][5:] == renewal[5:]
    [payment] = [record for record in records(phone) if record["expense"]]
    assert payment["total_amount"] == "1300000.000"

    # Undo takes the payment back, and with it the completion.
    page.get_by_role("button", name="Undo").click()
    eventually(lambda: reminders()["Pay insurance"]["due_date"] == renewal)
    assert len(records(phone)) == 2
    phone.button("Home").click()
    expect(page).to_have_url(HOME)
    phone.console.clear()  # Requests made offline, and the answer that was lost.
