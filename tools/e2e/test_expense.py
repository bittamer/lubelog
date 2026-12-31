"""Parking on a sparse vehicle, including a lost acknowledgement after an offline restart."""

import json
import sys
import time
from decimal import Decimal

import pytest
from phone import Phone, eventually, pending, said
from playwright.sync_api import Route, expect
from test_capture import KEPT, NewOwner, records
from test_vehicles import add_through_api

EXPENSES = "**/api/v1/garages/*/records/expenses/"


def motorcycle(new_owner: NewOwner, **options: object) -> Phone:
    phone = new_owner(**options)
    add_through_api(phone, "Vario 160", "motorcycle", "combustion")
    phone.open("/")
    expect(said(phone.page, "No odometer reading yet")).to_be_visible(timeout=15_000)
    return phone


def test_expense_parking_in_ten_seconds(
    new_owner: NewOwner, capfd: pytest.CaptureFixture[str]
) -> None:
    phone = motorcycle(new_owner)
    page = phone.page
    started = time.monotonic()
    phone.button("Add").click()
    page.get_by_role("button", name="Expense").click()
    phone.enter("Amount (IDR)", "5000")
    phone.button("Save expense").click()
    expect(page.get_by_role("group", name="Saved").first).to_be_visible()
    elapsed = round((time.monotonic() - started) * 1000)
    with capfd.disabled():
        print(f"\nParking, Add to saved: {elapsed} ms of 10000", file=sys.stderr)
    assert elapsed <= 10000
    eventually(lambda: len(records(phone)) == 1)
    [saved] = records(phone)
    assert saved["expense"] == {"category": "parking", "label": ""}
    assert saved["reading"] is None
    assert saved["total_amount"] == "5000.000"
    assert saved["currency"] == "IDR"
    phone.button("Add").click()
    page.get_by_role("button", name="Expense").click()
    expect(said(page, "Frequent choices")).to_be_visible()
    phone.shot("expense-frequent")
    page.go_back()
    expect(phone.button("Add")).to_be_visible()


def test_expense_offline_retry(new_owner: NewOwner) -> None:
    phone = motorcycle(new_owner, intercepts=True)
    page = phone.page
    eventually(lambda: "skwasm.wasm" in page.evaluate(KEPT))
    phone.context.set_offline(True)
    phone.button("Add").click()
    page.get_by_role("button", name="Expense").click()
    phone.enter("Amount (IDR)", "5000.125")
    phone.enter("Custom label (optional)", "Station")
    phone.button("Save expense").click()
    expect(page.get_by_role("group", name="Saved on this device", exact=True).first).to_be_visible()
    phone.button("History").click()
    expect(said(page, "Station").first).to_be_visible()
    page.reload()
    phone.ready()
    expect(said(page, "Station").first).to_be_visible()
    expect(pending(page).first).to_be_visible()
    phone.shot("expense-offline")
    sent: list[tuple[str, int]] = []

    def lose_first_answer(route: Route) -> None:
        answer = route.fetch()
        sent.append((route.request.post_data_json["client_id"], answer.status))
        if len(sent) == 1:
            route.abort("connectionreset")
        else:
            route.fulfill(response=answer)

    page.route(EXPENSES, lose_first_answer)
    phone.context.set_offline(False)
    expect(pending(page)).to_have_count(0, timeout=30_000)
    [payment] = records(phone)
    assert sent == [(payment["client_id"], 201), (payment["client_id"], 200)]
    assert payment["expense"]["label"] == "Station"
    assert sum(Decimal(row["total_amount"]) for row in records(phone)) == Decimal("5000.125")
    phone.console.clear()


def test_repeat_expense_then_undo(new_owner: NewOwner, capfd: pytest.CaptureFixture[str]) -> None:
    phone = motorcycle(new_owner)
    page = phone.page
    phone.button("Add").click()
    page.get_by_role("button", name="Expense").click()
    phone.enter("Amount (IDR)", "5000")
    phone.enter("Custom label (optional)", "Station")
    page.go_back()
    expect(phone.button("Add")).to_be_visible()
    phone.button("Settings").click()
    phone.button("Sign out").click()
    with page.expect_download() as download:
        phone.button("Export unsynced work").click()
    payload = json.loads(download.value.path().read_bytes())
    [draft] = payload["drafts"].values()
    assert json.loads(draft)["label"] == "Station"
    assert payload["records"] == []
    phone.button("Cancel").click()
    page.go_back()
    expect(phone.button("Add")).to_be_visible()
    page.reload()
    phone.ready()
    phone.button("Add").click()
    page.get_by_role("button", name="Expense").click()
    expect(said(page, "These are your unsaved changes").first).to_be_visible()
    phone.button("Save expense").click()
    eventually(lambda: len(records(phone)) == 1)
    [original] = records(phone)
    assert original["total_amount"] == "5000.000"
    assert original["expense"]["label"] == "Station"
    phone.button("History").click()
    said(page, "Station").first.click()
    expect(phone.button("Repeat")).to_be_visible()
    expect(phone.button("Undo")).to_have_count(0)
    started = time.monotonic()
    phone.button("Repeat").click()
    phone.button("Save expense").click()
    expect(phone.button("Undo")).to_be_visible()
    elapsed = round((time.monotonic() - started) * 1000)
    with capfd.disabled():
        print(f"Repeat expense to saved in {elapsed} ms of 5000", file=sys.stderr)
    assert elapsed <= 5000
    eventually(lambda: len(records(phone)) == 2)
    phone.button("Undo").click()
    expect(said(page, "Entry removed").first).to_be_visible()
    assert records(phone) == [original]
