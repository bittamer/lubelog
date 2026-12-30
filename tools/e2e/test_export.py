"""Take History and Stats along as a spreadsheet, and History on paper."""

import csv
import io
import re
from uuid import uuid4

import pytest
from phone import ORIGIN, NewPhone, Phone, add_account, said
from playwright.sync_api import Page, expect
from test_capture import NewOwner
from test_history import _seed_history


def _save(phone: Phone, action: str) -> tuple[str, list[dict[str, str]]]:
    with phone.page.expect_download() as download:
        phone.page.get_by_role("button", name=re.compile(f"^{action}")).click()
    name = download.value.suggested_filename
    content = download.value.path().read_bytes()
    expect(said(phone.page, f"Saved {name}").first).to_be_visible()
    assert content.startswith(b"\xef\xbb\xbf")
    text = content.decode("utf-8-sig")
    return name, list(csv.DictReader(io.StringIO(text, newline="")))


def _print(phone: Phone) -> Page:
    with phone.context.expect_page() as opened:
        phone.page.get_by_role("button", name=re.compile("^Print")).click()
    page = opened.value
    page.wait_for_load_state()
    return page


@pytest.mark.parametrize("theme", ["dark", "light"])
def test_history_is_saved_and_printed_as_filtered(new_owner: NewOwner, theme: str) -> None:
    phone = new_owner(theme, width=390)
    _seed_history(phone)
    phone.open("/history")
    page = phone.page
    expect(said(page, "Trans-Java").first).to_be_visible(timeout=15_000)

    phone.button("Export or print").click()
    expect(page).to_have_url(f"{ORIGIN}/history/export")
    name, rows = _save(phone, "Save as CSV")
    assert name == "odometrix-history.csv"
    # The month on the screen says 745,000.
    assert sum(float(row["Amount"]) for row in rows) == 745_000
    phone.shot(f"export-history-{theme}")
    page.go_back()
    expect(page).to_have_url(f"{ORIGIN}/history")

    phone.enter(re.compile("^Search history"), "tensioning")
    expect(said(page, "Trans-Java")).to_have_count(0)
    phone.button("Export or print").click()
    _, rows = _save(phone, "Save as CSV")
    assert [(row["Description"], row["Workshop"]) for row in rows] == [
        ("Oil change", "Bengkel Utama")
    ]

    printed = _print(phone)
    expect(printed.get_by_role("heading", name="All vehicles")).to_be_visible()
    expect(printed.get_by_text("Service · Oil change")).to_be_visible()
    expect(printed.get_by_text("Trans-Java")).to_have_count(0)
    # Every entry stays inside a phone's width.
    assert printed.evaluate("document.documentElement.scrollWidth <= innerWidth")
    background = printed.evaluate("getComputedStyle(document.body).backgroundColor")
    assert background == ("rgb(22, 22, 22)" if theme == "dark" else "rgb(238, 240, 241)")
    printed.evaluate("window.print = () => { document.title = 'printed'; }")
    printed.get_by_role("button", name="Print").click()
    expect(printed).to_have_title("printed")
    printed.emulate_media(media="print")
    expect(printed.get_by_role("button", name="Print")).to_be_hidden()
    assert (
        printed.evaluate("getComputedStyle(document.body).backgroundColor") == "rgb(255, 255, 255)"
    )
    # The scheme also colors the margins of the paper.
    scheme = printed.evaluate("getComputedStyle(document.documentElement).colorScheme")
    assert scheme == "light only"
    printed.emulate_media(media="screen")
    printed.get_by_role("link", name="Back to Odometrix").click()
    phone.ready(printed)
    expect(printed).to_have_url(f"{ORIGIN}/history")


def test_stats_are_saved_and_a_lost_connection_saves_nothing(new_owner: NewOwner) -> None:
    phone = new_owner("light", width=390)
    _seed_history(phone)
    page = phone.page
    phone.open("/stats")
    phone.button("Last 6 months").click()
    phone.button("All time").click()
    phone.button("Costs").click()
    expect(said(page, "745,000").first).to_be_visible(timeout=15_000)
    phone.button("Export").click()
    name, rows = _save(phone, "Save the results")
    assert name == "odometrix-costs-results.csv"
    totals = {row["Measure"]: row["Value"] for row in rows if row["Section"] == "Total"}
    assert totals == {"Energy cost": "250000", "Running cost": "575000", "Total cost": "745000"}
    name, rows = _save(phone, "Save the records")
    assert name == "odometrix-costs.csv"
    assert sum(float(row["Amount"]) for row in rows) == 745_000

    phone.context.set_offline(True)
    page.get_by_role("button", name=re.compile("^Save the records")).click()
    expect(said(page, re.compile("^Can’t reach Odometrix. Connect")).first).to_be_visible()
    phone.context.set_offline(False)
    phone.console.clear()  # The browser reports the request that found no connection.


def test_a_stranger_and_a_visitor_cannot_print(new_owner: NewOwner, new_phone: NewPhone) -> None:
    phone = new_owner("dark")
    _seed_history(phone)
    garage = phone.fetch("/api/v1/garages/")["personal_garage"]["id"]
    address = f"{ORIGIN}/print/garages/{garage}/history/"
    assert phone.context.request.get(address).status == 200
    stranger = new_phone("dark")
    stranger.page.goto(address)
    expect(stranger.page).to_have_url(re.compile("/sign-in$"))
    stranger.ready()
    stranger.username = f"stranger-{uuid4().hex[:8]}"
    add_account(stranger.username)
    stranger.sign_in()
    assert stranger.context.request.get(address).status == 404
