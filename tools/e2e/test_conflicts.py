"""Resolve a rejected record and likely duplicates from sync status through Needs attention."""

import json
import re
from uuid import uuid4

from phone import ORIGIN, Phone, eventually, said
from playwright.sync_api import expect
from test_attachments import INVOICE, attached, choose
from test_capture import KEPT, NewOwner, records, type_reading
from test_vehicles import add_through_api, garage_id


def _csrf(phone: Phone) -> dict[str, str]:
    token: str = phone.context.request.get(f"{ORIGIN}/api/v1/auth/session/").json()["csrf_token"]
    return {"X-CSRFToken": token}


def _archive(phone: Phone, vehicle_id: str) -> None:
    response = phone.context.request.post(
        f"{ORIGIN}/api/v1/garages/{garage_id(phone)}/vehicles/{vehicle_id}/archive/",
        headers=_csrf(phone),
    )
    assert response.status == 200, response.text()


def _add_fuel(phone: Phone, vehicle_id: str, occurred_at: str) -> dict[str, str]:
    client_id = str(uuid4())
    response = phone.context.request.post(
        f"{ORIGIN}/api/v1/garages/{garage_id(phone)}/records/fuel/",
        headers=_csrf(phone),
        data={
            "client_id": client_id,
            "vehicle_id": vehicle_id,
            "occurred_at": occurred_at,
            "total_amount": "250000.000",
            "currency": "IDR",
            "fuel": {
                "unit": "litre",
                "volume": "25.000",
                "unit_price": "10000.000",
                "grade": "Pertalite",
                "station": "SPBU Senayan",
                "fill": "full",
                "missed": False,
                "calculated": "none",
            },
            "reading": {"entered_value": "48201.0", "entered_unit": "km"},
            "notes": "",
        },
    )
    assert response.status == 201, response.text()
    return response.json()


def _upload_pdf(phone: Phone, vehicle_id: str, record_client_id: str, name: str) -> None:
    file_id = str(uuid4())
    response = phone.context.request.put(
        f"{ORIGIN}/api/v1/garages/{garage_id(phone)}/attachments/{file_id}/",
        headers=_csrf(phone),
        multipart={
            "vehicle_id": vehicle_id,
            "record_client_id": record_client_id,
            "file": {"name": name, "mimeType": "application/pdf", "buffer": INVOICE},
        },
    )
    assert response.status == 200, response.text()


def test_reassign_refused_archived_entry_with_attachment(new_owner: NewOwner) -> None:
    phone = new_owner("dark", width=360)
    avanza = add_through_api(phone, "Avanza", "car", "combustion")
    xsr = add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    phone.open("/history")
    page = phone.page
    expect(said(page, "Nothing logged yet")).to_be_visible(timeout=15_000)
    eventually(lambda: "main.dart" in page.evaluate(KEPT))

    # Save a reading with a receipt on Avanza (preselected in Add) while offline.
    phone.context.set_offline(True)
    phone.button("Add").click()
    page.get_by_role("button", name="Odometer").click()
    type_reading(phone, "18742")
    choose(phone, [("pump-receipt.pdf", INVOICE)])
    phone.button("Save reading").click()
    expect(page.get_by_role("group", name="Saved on this device", exact=True).first).to_be_visible()

    # Another device archives Avanza before this phone reconnects.
    _archive(phone, avanza)
    phone.context.set_offline(False)

    # Sync indicator shows the refusal -> open Sync -> Needs attention.
    expect(page.get_by_role("button", name="Sync: 1 not accepted")).to_be_visible(timeout=20_000)
    page.get_by_role("button", name="Sync: 1 not accepted").click()
    page.get_by_role("button", name=re.compile("^Needs attention")).click()

    expect(said(page, "Not accepted (1)")).to_be_visible()
    expect(said(page, "Affected fields")).to_be_visible()
    expect(said(page, "Vehicle").first).to_be_visible()
    expect(said(page, "1 attached file waiting")).to_be_visible()
    expect(said(page, "pump-receipt.pdf").first).to_be_visible()
    phone.shot("conflicts-refused")

    # Export downloads a private JSON snapshot without discarding the entry.
    with page.expect_download() as download:
        phone.button("Export").click()
    exported = json.loads(download.value.path().read_bytes())
    assert exported["format"] == "odometrix-pending-v1"
    assert len(exported["records"]) == 1
    assert len(exported["files"]) == 1

    # Reassign to XSR 155: both record and attached PDF sync cleanly to XSR 155.
    phone.button("Move to another vehicle").click()
    phone.button("XSR 155").click()
    expect(said(page, "Nothing needs attention")).to_be_visible(timeout=20_000)

    eventually(lambda: len(records(phone)) == 1 and len(attached(phone)) == 1)
    assert records(phone)[0]["vehicle_id"] == xsr
    assert attached(phone)[0]["vehicle_id"] == xsr
    assert attached(phone)[0]["record_client_id"] == records(phone)[0]["client_id"]
    phone.console.clear()


def test_resolve_likely_duplicate_keep_both_and_remove_one(new_owner: NewOwner) -> None:
    phone = new_owner("light", width=360)
    avanza = add_through_api(phone, "Avanza", "car", "combustion")
    first = _add_fuel(phone, avanza, "2026-12-29T06:25:00Z")
    _add_fuel(phone, avanza, "2026-12-29T06:29:00Z")
    _upload_pdf(phone, avanza, first["client_id"], "pump.pdf")

    phone.open("/history")
    page = phone.page
    expect(page.get_by_role("button", name="Sync: 1 need attention")).to_be_visible(timeout=20_000)
    page.get_by_role("button", name="Sync: 1 need attention").click()
    page.get_by_role("button", name=re.compile("^Needs attention")).click()

    expect(said(page, "Likely duplicates (1)")).to_be_visible()
    expect(said(page, "not a retry")).to_be_visible()
    expect(said(page, "pump.pdf")).to_be_visible()
    phone.shot("conflicts-duplicate")

    # Keep both leaves both records and the receipt intact and clears the indicator.
    phone.button("Keep both").click()
    expect(said(page, "Nothing needs attention")).to_be_visible(timeout=15_000)
    assert len(records(phone)) == 2
    assert len(attached(phone)) == 1
    phone.button("Close").click()
    expect(page.get_by_role("button", name=re.compile("^Sync:"))).to_have_count(0, timeout=15_000)

    # A third independent duplicate can be removed explicitly without affecting the first two.
    _add_fuel(phone, avanza, "2026-12-29T06:31:00Z")
    page.reload()
    phone.ready()
    expect(page.get_by_role("button", name=re.compile(r"Sync: \d+ need attention"))).to_be_visible(
        timeout=20_000
    )
    page.get_by_role("button", name=re.compile(r"Sync: \d+ need attention")).click()
    page.get_by_role("button", name=re.compile("^Needs attention")).click()
    expect(said(page, "Likely duplicates")).to_be_visible()

    # Remove the newest (third) entry; confirm explicitly.
    phone.button("Remove this entry").first.click()
    expect(said(page, "stay untouched")).to_be_visible()
    phone.button("Delete permanently").click()
    expect(said(page, "Nothing needs attention")).to_be_visible(timeout=20_000)
    assert len(records(phone)) == 2
    assert len(attached(phone)) == 1
