"""Whole owner stories for a release: work that outlives a restored server, a yearly payment,
cleared copies and imported garages, each with a phone that goes offline in between."""

import re
import shutil
import sys
import time
from datetime import UTC, date, datetime, timedelta
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path
from typing import Any
from uuid import uuid4

import pytest
from phone import HOME, ORIGIN, Phone, compose, eventually, said
from playwright.sync_api import Route, expect
from test_attachments import attached, choose, on_device, on_disk, png
from test_capture import NewOwner, records
from test_export import _save
from test_legacy import ADDED, SOURCE, import_for, source
from test_offline import kept_for_offline, reload_offline, write
from test_vehicles import add_through_api, garage_id

__all__ = ["source"]
CARE = f"{ORIGIN}/care"
VISITS = "**/api/v1/garages/*/records/maintenance/"
PAYMENTS = "**/api/v1/garages/*/records/expenses/"
RECEIPT = png(600, 1200)
SPARSE = SOURCE.parents[1] / "sparse" / "data"


def on_server(phone: Phone, script: str) -> str:
    """Change the garage behind the app's back, as a restore or an operator would."""
    start = (
        "from datetime import *; from uuid import *; from apps.care.models import Reminder;"
        "from apps.records.models import Record; from apps.sync.models import Change;"
        f"g = UUID({garage_id(phone)!r})\n"
    )
    return compose("exec", "-T", "web", "python", "manage.py", "shell", "-c", start + script)


def reminders(phone: Phone) -> dict[str, dict[str, Any]]:
    rows = phone.fetch(f"/api/v1/garages/{garage_id(phone)}/reminders/")["reminders"]
    return {row["title"]: row for row in rows}


class FirstAnswerLost:
    """Let the server commit, then drop its first answer. Everything after that arrives."""

    def __init__(self) -> None:
        self.online, self.sent = False, []  # type: ignore[var-annotated]

    def __call__(self, route: Route) -> None:
        if not self.online:  # Fetching here would reach the server although the phone is offline.
            route.abort("internetdisconnected")
            return
        answer = route.fetch()
        self.sent.append(answer.status)
        if len(self.sent) == 1:
            route.abort("connectionreset")
        else:
            route.fulfill(response=answer)


def item(phone: Phone, text: str) -> Any:
    return phone.page.get_by_role("button", name=re.compile(text, re.S)).first


def test_a_restored_server_gets_offline_work_once_and_gives_all_of_care_back(
    new_owner: NewOwner,
) -> None:
    """Two visits a year and no readings. The server comes back from a backup, so it knows no
    position of this phone, while a finished service with its receipt still waits here."""
    phone = new_owner()
    page = phone.page
    page.goto("about:blank")
    beat = add_through_api(phone, "Honda Beat", "motorcycle", "combustion")
    today = datetime.now(UTC).date()

    def ids() -> dict[str, str]:
        return {"client_id": str(uuid4()), "vehicle_id": beat}

    work = {"maintenance": {"category": "service"}}
    for day, text in (("2026-02-10", "First service"), ("2026-08-12", "Second service")):
        visit = {"occurred_at": f"{day}T05:00:00Z", "description": text}
        write(phone, "POST", "records/maintenance/", data=ids() | work | visit)
    half = {"every": 6, "period": "month"}
    for body in (
        {"title": "Service", "due_date": str(today + timedelta(days=3)), "repeat": half},
        {"title": "Chain", "due_date": str(today + timedelta(days=9)), "repeat": half},
        {"title": "Brake pads", "due_date": str(today + timedelta(days=2))},
        {"title": "Compare tires"},
    ):
        write(phone, "POST", "reminders/", data=ids() | body)
    chain = reminders(phone)["Chain"]
    pause = f"reminders/{chain['id']}/pause/?version={chain['version']}"
    write(phone, "POST", pause, data={"paused": True})
    before = reminders(phone)

    answers: list[int] = []
    phone.context.on(
        "response",
        lambda answer: answers.append(answer.status) if "/changes/" in answer.url else None,
    )
    visits = FirstAnswerLost()
    page.route(VISITS, visits)
    phone.open("/history")
    # Records and the position they end at reach the phone together.
    expect(said(page, "Second service").first).to_be_visible(timeout=30_000)
    kept_for_offline(phone)
    phone.care().click()
    expect(item(phone, "^Service.*Due soon")).to_be_visible()

    # Offline: a draft that stays one, and the service with its receipt.
    phone.context.set_offline(True)
    phone.button("Add").click()
    page.get_by_role("button", name="Expense").click()
    phone.enter("Amount (IDR)", "7000")
    page.go_back()
    expect(page).to_have_url(CARE)
    item(phone, "^Service.*Due soon").click()
    phone.button("Log this work").click()
    expect(page.get_by_role("checkbox", name=re.compile("^Service"))).to_be_checked()
    choose(phone, [("nota.png", RECEIPT)])
    phone.button("Save visit").click()
    expect(page).to_have_url(CARE)
    expect(said(page, "Not synced yet").first).to_be_visible()
    reload_offline(phone)
    expect(said(page, "Not synced yet").first).to_be_visible(timeout=30_000)
    assert len(records(phone)) == 2

    # The restore lost a visit without a trace. Somebody has used the server since.
    on_server(
        phone,
        "lost = Record.objects.get(garage=g, description='Second service'); lost.delete()\n"
        "Change.objects.filter(garage=g, target=lost.client_id).delete()\n"
        "for row in Change.objects.filter(garage=g):\n    row.cursor = uuid4(); row.save()\n\n"
        "Reminder.objects.filter(garage=g, title='Compare tires').update(title='Order tires')\n"
        "Reminder.objects.filter(garage=g, title='Brake pads').delete()",
    )
    answers.clear()
    visits.online = True
    phone.context.set_offline(False)
    expect(said(page, "Not synced yet")).to_have_count(0, timeout=60_000)
    eventually(lambda: len(attached(phone)) == 1, 60)
    assert visits.sent == [201, 200], "one visit, although its first answer was lost"
    for _ in range(100):  # Playwright hands out events only while it is asked to do something.
        if 410 in answers and answers[-1] == 200:
            break
        page.wait_for_timeout(200)
    assert 410 in answers and answers[-1] == 200, answers

    after = reminders(phone)
    assert set(after) == {"Service", "Chain", "Order tires"}
    assert after["Service"]["id"] != before["Service"]["id"]
    assert after["Service"]["due_date"] > str(today + timedelta(days=170))
    assert after["Chain"] == before["Chain"]
    texts = [record["description"] for record in records(phone)]
    assert sorted(texts) == ["First service", "Service"]
    assert len(on_disk(phone)) == 1

    def restored() -> None:
        expect(item(phone, "^Service.*On track")).to_be_visible(timeout=30_000)
        expect(item(phone, "^Order tires")).to_be_visible()
        expect(said(page, "Planned · 1").first).to_be_visible()
        expect(said(page, "Paused · 1").first).to_be_visible()
        expect(page.get_by_role("button", name=re.compile("^Brake pads"))).to_have_count(0)

    restored()
    phone.shot("release-expired-cursor")
    # The phone holds the same without the server, and its draft.
    reload_offline(phone)
    restored()
    phone.button("History").click()
    expect(said(page, "First service").first).to_be_visible()
    expect(said(page, "Second service")).to_have_count(0)
    phone.button("Add").click()
    page.get_by_role("button", name="Expense").click()
    expect(said(page, "These are your unsaved changes")).to_be_visible(timeout=15_000)
    assert visits.sent == [201, 200]
    phone.context.set_offline(False)
    phone.console.clear()  # Requests made offline, the lost answer and the 410.


@pytest.mark.parametrize(("theme", "width"), [("dark", 393), ("light", 320)])
def test_a_yearly_payment_from_its_first_plan_to_the_next_year(
    new_owner: NewOwner, theme: str, width: int
) -> None:
    phone = new_owner(theme, width)
    page = phone.page
    add_through_api(phone, "Avanza", "car", "combustion")
    payments = FirstAnswerLost()
    payments.online = True
    page.route(PAYMENTS, payments)
    phone.open("/care")
    phone.button("Add reminder").click()
    phone.button("Payment").click()
    phone.enter("Usual amount (optional) (IDR)", "1250000")
    phone.button("Repeats").click()
    expect(said(page, "Renewals keep their date").first).to_be_visible()
    phone.enter("Repeat by time (optional)", "12")
    when, ok = page.get_by_role("button", name=re.compile("^Next due date")), phone.button("OK")
    for _ in range(3):  # It is below the fold, and a tap while the form still scrolls is lost.
        when.scroll_into_view_if_needed()
        page.wait_for_timeout(500)
        when.click()
        page.wait_for_timeout(1000)
        if ok.is_visible():
            break
    ok.click()
    phone.shot(f"release-payment-form-{theme}")
    phone.button("Save reminder").click()
    expect(page).to_have_url(CARE)
    planned = reminders(phone)["Insurance"]
    due = date.fromisoformat(planned["due_date"])
    assert planned["repeat"]["fixed"] and planned["payment"]["total_amount"] == "1250000.000"
    assert records(phone) == [], "a plan is no spending"
    expect(item(phone, "^Insurance.*Due")).to_be_visible()
    kept_for_offline(phone)

    # Paid without a connection, at another price than last year.
    payments.online = False
    phone.context.set_offline(True)
    item(phone, "^Insurance.*Due").click()
    phone.button("Log this payment").click()
    expect(page.get_by_role("checkbox", name=re.compile("^Insurance"))).to_be_checked()
    phone.enter("Amount (IDR)", "1300000")
    phone.button("Save expense").click()
    expect(page).to_have_url(CARE)
    expect(said(page, "Not synced yet").first).to_be_visible()
    reload_offline(phone)
    expect(said(page, "Not synced yet").first).to_be_visible(timeout=30_000)
    payments.online = True
    phone.context.set_offline(False)
    expect(said(page, "Not synced yet")).to_have_count(0, timeout=60_000)
    assert payments.sent == [201, 200]
    [paid] = records(phone)
    assert paid["total_amount"] == "1300000.000"
    assert [row["outcome"] for row in paid["completes"]["reminders"]] == ["completed"]
    following = reminders(phone)["Insurance"]
    assert following["id"] != planned["id"]
    assert following["due_date"][:4] == str(due.year + 1)
    assert following["due_date"][5:7] == planned["due_date"][5:7]
    assert following["payment"]["total_amount"] == "1250000.000", "the usual amount stays"

    # It counts once, and a corrected amount moves no date.
    phone.button("Stats").click()
    phone.button("Costs").click()
    expect(said(page, "1,300,000").first).to_be_visible(timeout=15_000)
    phone.button("History").click()
    page.get_by_role("button", name=re.compile("Insurance.*1,300,000", re.S)).first.click()
    expect(said(page, "Completed Insurance").first).to_be_visible()
    phone.shot(f"release-payment-paid-{theme}")
    phone.button("Edit record").click()
    phone.enter("Amount (IDR)", "1350000")
    phone.button("Save changes").click()
    eventually(lambda: records(phone)[0]["total_amount"] == "1350000.000")
    assert reminders(phone)["Insurance"]["due_date"] == following["due_date"]

    # Deleting the payment opens this year's again and takes the spending back.
    [paid] = records(phone)
    write(phone, "DELETE", f"records/{paid['id']}/?version={paid['version']}")
    assert reminders(phone)["Insurance"]["due_date"] == planned["due_date"]
    phone.open("/care")
    expect(item(phone, "^Insurance.*Due")).to_be_visible(timeout=30_000)
    phone.console.clear()  # Requests made offline, and the answer that was lost.


def test_clearing_copies_keeps_what_was_never_sent(new_owner: NewOwner) -> None:
    phone = new_owner()
    page = phone.page
    page.goto("about:blank")
    xsr = add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    ids = {"client_id": str(uuid4()), "vehicle_id": xsr}
    write(phone, "POST", "reminders/", data=ids | {"title": "Chain service"})
    phone.open("/")
    expect(phone.button("Add")).to_be_visible(timeout=30_000)
    kept_for_offline(phone)
    phone.context.set_offline(True)
    phone.button("Add").click()
    page.get_by_role("button", name="Expense").click()
    phone.enter("Amount (IDR)", "5000")
    choose(phone, [("nota.png", RECEIPT)])
    phone.button("Save expense").click()
    expect(page).to_have_url(HOME)
    phone.button("Settings").click()
    page.get_by_role("button", name=re.compile("^Sync and storage")).click()
    phone.button("Clear cached data").click()
    expect(said(page, "Cached data cleared")).to_be_visible(timeout=15_000)
    phone.shot("release-cleared-copies")
    assert len(on_device(page)) == 1

    # Not even a restart loses it. The garage says that it is away, not that it is empty.
    reload_offline(phone)
    page.goto(ORIGIN)
    phone.ready()
    expect(said(page, "aren’t on this device yet").first).to_be_visible(timeout=30_000)
    expect(said(page, "No vehicles yet")).to_have_count(0)
    assert len(on_device(page)) == 1
    assert records(phone) == []
    phone.context.set_offline(False)
    eventually(lambda: len(attached(phone)) == 1, 60)
    [paid] = records(phone)
    assert (paid["total_amount"], attached(phone)[0]["record_client_id"]) == (
        "5000.000",
        paid["client_id"],
    )
    phone.care().click()
    expect(item(phone, "^Chain service")).to_be_visible(timeout=30_000)
    phone.console.clear()  # Requests made offline.


def read_all(phone: Phone) -> str:
    """Everything on a page, which builds only what is near the screen."""
    page, found, still = phone.page, "", 0
    page.mouse.move(180, 500)
    for _ in range(60):
        texts = page.locator("flt-semantics-host").all_inner_texts()
        text = "\n".join(texts).replace("\u00a0", " ")
        still = still + 1 if text in found else 0
        if still > 1:
            break
        found += "\n" + text
        page.mouse.wheel(0, 500)
        page.wait_for_timeout(150)
    page.mouse.wheel(0, -100_000)
    return found


def shown_as(row: dict[str, str]) -> set[str]:
    """How the app may write one of the server's figures."""
    value, unit = Decimal(row["Value"]), row["Unit"]
    whole = value.quantize(Decimal(1), ROUND_HALF_UP)
    if unit == "IDR":
        return {f"Rp {whole:,}", f"{value:,} IDR"}
    if unit in {"km", "days"}:
        return {f"{whole:,} {unit}"}
    if unit in {"L", "kWh"}:
        places = value.quantize(Decimal("0.01"), ROUND_HALF_UP)
        return {f"{places:,} {unit}", f"{places.normalize():,f} {unit}"}
    if unit == "km/kWh":
        return {f"{value.quantize(Decimal('0.1'), ROUND_HALF_UP)} {unit}"}
    assert row["Measure"].startswith("Visits"), row
    return {f"{whole} visits", f"Missing totals · {whole}"}


def test_seven_years_of_five_vehicles_add_up_alike_on_both_sides(
    new_owner: NewOwner, source: Path, capfd: pytest.CaptureFixture[str]
) -> None:
    """The phone calculates from its own copy, in Dart. The spreadsheet comes from Django."""
    phone = new_owner("dark")
    page = phone.page
    page.goto("about:blank")
    assert ADDED in import_for(phone, source)
    started = time.monotonic()
    phone.open("/")
    expect(page.get_by_role("heading", name="All vehicles")).to_be_visible(timeout=60_000)
    expect(said(page, "Toyota Avanza 1.5 G").first).to_be_visible(timeout=60_000)
    first = time.monotonic() - started
    kept_for_offline(phone)
    phone.button("Stats").click()
    phone.button("Last 6 months").click()
    phone.button("All time").click()
    phone.button("Costs").click()
    # The sold Ertiga comes last, and until then the page says that it is partial.
    expect(said(page, re.compile("^Rp\\s210,428,772$")).first).to_be_visible(timeout=60_000)
    expect(said(page, "Partial offline history")).to_have_count(0)

    server: dict[str, list[dict[str, str]]] = {}
    for tab in ("Costs", "Energy", "Distance", "Maintenance"):
        phone.button(tab).click()
        phone.button("Export").click()
        _, server[tab] = _save(phone, "Save the results")
        page.go_back()

    phone.context.set_offline(True)
    page.goto(ORIGIN)
    started = time.monotonic()
    phone.ready()
    expect(said(page, "Toyota Avanza 1.5 G").first).to_be_visible(timeout=60_000)
    again = time.monotonic() - started
    phone.button("Stats").click()
    compared = 0
    for tab, rows in server.items():
        phone.button(tab).click()
        text = read_all(phone)
        phone.shot(f"release-years-{tab.lower()}")
        for row in rows:
            if row["Section"] not in {"Total", "By vehicle", "By category"} or (
                "/" in row["Unit"] and row["Unit"] != "km/kWh"
            ):
                continue
            assert any(form in text for form in shown_as(row)), (tab, row)
            compared += 1
    assert compared > 50
    with capfd.disabled():
        print(
            f"\n548 records: online in {first:.1f}s, offline in {again:.1f}s, {compared} figures",
            file=sys.stderr,
        )
    phone.console.clear()  # Requests made offline.


def test_two_services_a_year_are_enough(new_owner: NewOwner, tmp_path: Path) -> None:
    """The other LubeLogger garage. No price, fuel or reading, and still a history and a plan."""
    phone = new_owner("light", width=320)
    page = phone.page
    page.goto("about:blank")
    tmp_path.chmod(0o755)
    copy = tmp_path / "lubelogger"
    shutil.copytree(SPARSE, copy)
    for path in [copy, *copy.rglob("*")]:
        path.chmod(0o755 if path.is_dir() else 0o644)
    said_ = compose(
        "run", "--rm", "--no-deps", "-T", "--volume", f"{copy}:/legacy:ro", "worker",
        "python", "manage.py", "import_legacy", "--litedb", "/legacy/cartracker.db",
        "--media", "/legacy", "--installation", phone.username,
        "--vehicle", f"1={phone.username}", "--class", "1=motorcycle",
        "--currency", "IDR", "--distance-unit", "km", "--fuel-unit", "litre",
    )  # fmt: skip
    assert "Imported: vehicles 1, records 6" in said_
    phone.open("/")
    expect(phone.button("Honda Beat")).to_be_visible(timeout=30_000)
    kept_for_offline(phone)
    phone.shot("release-sparse-home")
    phone.button("History").click()
    services = page.get_by_role("button", name=re.compile("2025", re.S))
    expect(services.first).to_be_visible()
    assert len(records(phone)) == 6

    phone.button("Stats").click()
    phone.button("Last 6 months").click()
    phone.button("All time").click()
    phone.button("Maintenance").click()
    expect(said(page, "6 visits").first).to_be_visible(timeout=15_000)
    reload_offline(phone)
    for tab in ("Costs", "Energy", "Distance"):
        phone.button(tab).click()
        text = read_all(phone)
        # What nobody wrote down is unknown, and never zero.
        assert not re.search(r"Rp 0\b|(?<![\d.,])0 (km|L)\b", text), (tab, text)
    phone.context.set_offline(False)

    # The next one is planned from the last, half a year on.
    phone.open("/history")
    services.first.click()
    phone.button("Schedule next time").click()
    phone.enter("Repeat by time (optional)", "6")
    phone.button("Save reminder").click()
    eventually(lambda: len(reminders(phone)) == 1)
    [plan] = reminders(phone).values()
    assert plan["due_date"] == "2026-02-12"
    phone.open("/")
    expect(item(phone, "Overdue")).to_be_visible(timeout=30_000)
    phone.shot("release-sparse-care")
    phone.console.clear()  # Requests made offline.
