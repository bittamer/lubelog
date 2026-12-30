"""Installed apps of the previous release hold unsent work while server and app are upgraded.

Each story runs on its own phone up to upgrade(), which returns once the next release answers. That
release has newer tables on the server and on the device, and wants a label on every payment.
"""

import base64
import json
import re
from collections.abc import Callable
from typing import Any

from installed import InstalledApp
from phone import ORIGIN, SIGN_IN, compose, eventually, said
from playwright.sync_api import Route, expect
from test_attachments import UPLOADS, attached, choose, on_disk, png
from test_capture import READINGS, open_form, records, type_reading

Upgrade = Callable[[], None]
RECEIPT = png(600, 1200)

# Change bytes of the closed app's database without changing their number, so SQLite never notices.
PATCH = """async ([before, after]) => {
  const old = new TextEncoder().encode(before), next = new TextEncoder().encode(after);
  let changed = 0;
  const walk = async folder => {
    for await (const [name, entry] of folder.entries()) {
      if (entry.kind === 'directory') { await walk(entry); continue; }
      const bytes = new Uint8Array(await (await entry.getFile()).arrayBuffer());
      for (let at = 0; at + old.length <= bytes.length; at++) {
        if (!old.every((byte, index) => bytes[at + index] === byte)) continue;
        const file = await entry.createWritable({ keepExistingData: true });
        await file.write({ type: 'write', position: at, data: next });
        await file.close();
        changed++;
      }
    }
  };
  await walk(await navigator.storage.getDirectory());
  return changed;
}"""


def saved(app: InstalledApp) -> None:
    expect(
        app.page.get_by_role("group", name="Saved on this device", exact=True).first
    ).to_be_visible()


def save_reading(app: InstalledApp, value: str = "18742", photo: bool = True) -> None:
    open_form(app)
    type_reading(app, value)
    if photo:
        choose(app, [("nota.png", RECEIPT)])
    app.button("Save reading").click()
    saved(app)


def save_parking(app: InstalledApp, label: str = "") -> None:
    app.button("Add").click()
    app.page.get_by_role("button", name="Expense").click()
    app.enter("Amount (IDR)", "5000")
    if label:
        app.enter("Custom label (optional)", label)
    choose(app, [("nota.png", RECEIPT)])
    app.button("Save expense").click()
    saved(app)


def arrived_once(app: InstalledApp) -> tuple[str, str]:
    """Exactly one record with one photo, and nothing left on the phone. Returns their IDs."""
    eventually(lambda: len(attached(app)) == 1, 40)
    [record], [photo] = records(app), attached(app)
    assert photo["record_client_id"] == record["client_id"]
    assert len(on_disk(app)) == 1
    expect(app.page.get_by_role("button", name=re.compile("^Sync:"))).to_have_count(0)
    return record["client_id"], photo["client_id"]


def updated(app: InstalledApp, before: str, builds: list[str]) -> None:
    """This page runs the next release on migrated storage, and no file of the old one is kept."""
    assert app.runs() != before
    assert app.schema() > 10
    eventually(lambda: len(app.builds()) == 1 and app.builds() != builds)


def needs_attention(app: InstalledApp) -> None:
    status = app.page.get_by_role("button", name="Sync: 1 not accepted")
    expect(status).to_be_visible(timeout=40_000)
    status.click()
    app.page.get_by_role("button", name=re.compile("^Needs attention")).click()
    expect(said(app.page, "Not accepted (1)")).to_be_visible()


def export(app: InstalledApp) -> dict[str, Any]:
    with app.page.expect_download() as download:
        app.button("Export").click()
    exported: dict[str, Any] = json.loads(download.value.path().read_bytes())
    assert exported["format"] == "odometrix-pending-v1"
    [file] = exported["files"]
    assert base64.b64decode(file["base64"]) == RECEIPT
    return exported


def test_unsent_work_waits_for_the_same_account(app: InstalledApp, upgrade: Upgrade) -> None:
    app.context.set_offline(True)
    save_reading(app)
    before, builds = app.runs(), app.builds()
    assert app.schema() == 10
    app.close()
    upgrade()
    compose(
        "exec", "-T", "web", "python", "manage.py", "revoke_sessions", "--username", app.username
    )

    app.relaunch()
    expect(app.page).to_have_url(SIGN_IN)
    app.shot("pwa-upgrade-sign-in")
    assert app.answers == []
    app.sign_in()
    record, photo = arrived_once(app)
    assert app.answers == [("POST", record, 201), ("PUT", photo, 200)]
    updated(app, before, builds)
    app.close()

    # The next release opens without the server as well, with what it sent.
    app.start()
    app.context.set_offline(True)
    app.launch()
    app.button("History").click()
    expect(said(app.page, "18,742\u00a0km").first).to_be_visible()
    assert app.runs() != before
    app.shot("pwa-upgrade-offline")


def test_a_record_whose_answer_was_lost_is_sent_again(app: InstalledApp, upgrade: Upgrade) -> None:
    app.context.set_offline(True)
    save_reading(app)
    before, builds = app.runs(), app.builds()
    sent: list[int] = []

    def lose(route: Route) -> None:
        if not sent:
            sent.append(route.fetch().status)  # The old server has committed when this returns.
        route.abort("connectionreset")

    app.page.route(READINGS, lose)
    app.context.set_offline(False)
    eventually(lambda: len(records(app)) == 1)
    app.close()
    assert sent == [201]
    upgrade()

    app.relaunch()
    record, photo = arrived_once(app)
    assert app.answers == [("POST", record, 200), ("PUT", photo, 200)]
    updated(app, before, builds)


def test_a_photo_whose_answer_was_lost_is_sent_again(app: InstalledApp, upgrade: Upgrade) -> None:
    app.context.set_offline(True)
    save_reading(app)
    before, builds = app.runs(), app.builds()
    sent: list[str] = []

    def lose(route: Route) -> None:
        if route.request.method == "PUT" and not sent:
            assert route.fetch().ok
            sent.append(route.request.url.rstrip("/").split("/")[-1])
        route.abort("connectionreset")

    app.page.route(UPLOADS, lose)
    app.context.set_offline(False)
    eventually(lambda: len(attached(app)) == 1)
    app.close()
    upgrade()

    app.relaunch()
    eventually(lambda: bool(app.answers), 40)
    _, photo = arrived_once(app)
    assert sent == [photo]
    assert app.answers == [("PUT", photo, 200)]
    updated(app, before, builds)


def test_an_app_left_open_talks_to_the_next_server(app: InstalledApp, upgrade: Upgrade) -> None:
    app.context.set_offline(True)
    save_reading(app)
    before, builds = app.runs(), app.builds()
    upgrade()

    # The older app still runs. The next server takes its record, but the answer never arrives.
    sent: list[int] = []

    def lose(route: Route) -> None:
        if not sent:
            sent.append(route.fetch().status)
        route.abort("connectionreset")

    app.page.route(READINGS, lose)
    app.context.set_offline(False)
    eventually(lambda: len(records(app)) == 1, 40)
    assert (sent, app.runs(), attached(app)) == ([201], before, [])

    app.page.unroute(READINGS)
    app.answers.clear()
    app.page.reload()
    app.ready()
    record, photo = arrived_once(app)
    assert ("POST", record, 200) in app.answers
    assert [answer for answer in app.answers if answer[0] == "PUT"] == [("PUT", photo, 200)]
    updated(app, before, builds)


def test_an_entry_the_next_server_refuses_can_be_exported_and_corrected(
    app: InstalledApp, upgrade: Upgrade
) -> None:
    app.context.set_offline(True)
    save_parking(app)
    save_reading(app, photo=False)
    before, builds = app.runs(), app.builds()
    app.close()
    upgrade()

    app.relaunch()
    needs_attention(app)
    expect(said(app.page, "Expense").first).to_be_visible()
    app.shot("pwa-upgrade-refused")
    assert [record["record_type"] for record in records(app)] == ["reading"]
    [refused] = export(app)["records"]
    assert (refused["lastError"], refused["attempts"]) == ("invalid", 1)

    app.button("Correct").click()
    app.enter("Custom label (optional)", "Station")
    app.button("Save changes").click()
    eventually(lambda: len(attached(app)) == 1, 40)
    [payment] = [r for r in records(app) if r["record_type"] == "expense"]
    assert (payment["client_id"], payment["expense"]["label"]) == (refused["clientId"], "Station")
    assert attached(app)[0]["record_client_id"] == payment["client_id"]
    assert (len(records(app)), len(on_disk(app))) == (2, 1)
    updated(app, before, builds)


def test_an_entry_the_next_app_cannot_read_waits_and_can_be_exported(
    app: InstalledApp, upgrade: Upgrade
) -> None:
    app.context.set_offline(True)
    save_parking(app, "Station")
    save_reading(app, photo=False)
    app.close()
    upgrade()

    known, unknown = '"category":"parking"', '"category":"valet.."'

    def patch(before: str, after: str) -> None:
        app.start()
        app.page.goto(f"{ORIGIN}/api/v1/live/")
        assert app.page.evaluate(PATCH, [before, after]) >= 1

    patch(known, unknown)
    app.launch()
    needs_attention(app)
    expect(said(app.page, "Entry from another version")).to_be_visible()
    app.shot("pwa-upgrade-unreadable")
    [kept] = export(app)["records"]
    assert (json.loads(kept["expenseJson"])["category"], kept["attempts"]) == ("valet..", 0)
    assert [record["record_type"] for record in records(app)] == ["reading"]
    app.close()

    # A release that knows it again sends it without being asked.
    patch(unknown, known)
    app.launch()
    eventually(lambda: len(attached(app)) == 1, 40)
    [payment] = [r for r in records(app) if r["record_type"] == "expense"]
    assert payment["client_id"] == kept["clientId"]
    assert (len(records(app)), len(on_disk(app))) == (2, 1)
