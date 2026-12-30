"""Search, filters, monthly totals, detail round-trip and wide table on History."""

import re
from uuid import uuid4

import pytest
from phone import ORIGIN, Phone, eventually, said
from playwright.sync_api import expect
from test_capture import KEPT, NewOwner
from test_vehicles import add_through_api


def _post_record(phone: Phone, garage_id: str, endpoint: str, payload: dict[str, object]) -> None:
    response = phone.context.request.post(
        f"{ORIGIN}/api/v1/garages/{garage_id}/records/{endpoint}/",
        data=payload,
        headers={"X-CSRFToken": phone.fetch("/api/v1/auth/session/")["csrf_token"]},
    )
    assert response.status == 201, f"{endpoint} failed: {response.status} {response.text()}"


def _seed_history(phone: Phone) -> None:
    avanza = add_through_api(phone, "Avanza", "car", "combustion")
    xsr = add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    garage_id = phone.fetch("/api/v1/garages/")["personal_garage"]["id"]

    _post_record(
        phone,
        garage_id,
        "fuel",
        {
            "client_id": str(uuid4()),
            "vehicle_id": avanza,
            "occurred_at": "2026-12-20T09:00:00Z",
            "total_amount": "250000.000",
            "currency": "IDR",
            "fuel": {
                "unit": "litre",
                "volume": "20.000",
                "grade": "Pertamax",
                "station": "SPBU Senayan",
                "fill": "full",
                "missed": False,
                "calculated": "none",
            },
            "reading": {"entered_value": "48612.0", "entered_unit": "km"},
        },
    )
    _post_record(
        phone,
        garage_id,
        "maintenance",
        {
            "client_id": str(uuid4()),
            "vehicle_id": xsr,
            "occurred_at": "2026-12-18T10:15:00Z",
            "description": "Oil change",
            "total_amount": "325000.000",
            "currency": "IDR",
            "maintenance": {
                "category": "service",
                "workshop": "Bengkel Utama",
                "tags": ["warranty", "routine"],
                "items": [{"description": "Chain tensioning", "amount": "40000.000"}],
            },
        },
    )
    _post_record(
        phone,
        garage_id,
        "expenses",
        {
            "client_id": str(uuid4()),
            "vehicle_id": avanza,
            "occurred_at": "2026-12-15T16:20:00Z",
            "total_amount": "170000.000",
            "currency": "IDR",
            "expense": {"category": "tolls", "label": "Trans-Java"},
        },
    )


@pytest.mark.parametrize("theme", ["dark", "light"])
def test_history_search_filters_and_detail_roundtrip(new_owner: NewOwner, theme: str) -> None:
    phone = new_owner(theme, width=390)
    _seed_history(phone)
    phone.open("/history")
    page = phone.page
    expect(said(page, "December 2026").first).to_be_visible(timeout=15_000)
    # Recorded spending sums saved totals once: 250k + 325k + 170k = 745,000.
    expect(said(page, "745,000").first).to_be_visible()
    eventually(lambda: "main.dart" in page.evaluate(KEPT))

    # Go offline and exercise client-side search, filters, empty-filter state and detail round-trip.
    phone.context.set_offline(True)
    phone.enter(re.compile("^Search history"), "tensioning")
    expect(said(page, "Oil change").first).to_be_visible()
    expect(said(page, "Trans-Java")).to_have_count(0)

    # Open RecordSheet and close it — search filter must be preserved.
    said(page, "Oil change").first.click()
    expect(said(page, "Bengkel Utama").first).to_be_visible()
    phone.button("Close").click()
    expect(said(page, "Oil change").first).to_be_visible()
    expect(said(page, "Trans-Java")).to_have_count(0)

    # Empty-filter state is distinct from an empty garage.
    phone.enter(re.compile("^Search history"), "no-such-workshop-xyz")
    expect(page.get_by_role("group", name=re.compile("^No matching records"))).to_be_visible()
    expect(page.get_by_role("group", name=re.compile("^Nothing logged yet"))).to_have_count(0)
    phone.button("Clear filters").first.click()
    expect(said(page, "Trans-Java").first).to_be_visible()

    # Category and tag filters work offline.
    phone.button("Filters").click()
    phone.button("#warranty").click()
    expect(said(page, "Oil change").first).to_be_visible()
    expect(said(page, "Trans-Java")).to_have_count(0)
    phone.shot(f"history-phone-{theme}")
    phone.context.set_offline(False)


def test_history_wide_table_layout(new_owner: NewOwner) -> None:
    phone = new_owner("dark", width=1180, height=720)
    avanza = add_through_api(phone, "Avanza", "car", "combustion")
    add_through_api(phone, "XSR 155", "motorcycle", "combustion")
    garage_id = phone.fetch("/api/v1/garages/")["personal_garage"]["id"]

    _post_record(
        phone,
        garage_id,
        "expenses",
        {
            "client_id": str(uuid4()),
            "vehicle_id": avanza,
            "occurred_at": "2026-12-15T16:20:00Z",
            "total_amount": "170000.000",
            "currency": "IDR",
            "expense": {"category": "tolls", "label": "Trans-Java"},
        },
    )

    phone.open("/history")
    page = phone.page
    header = page.get_by_role("group", name=re.compile("Date Vehicle .*Recorded amount"))
    expect(header).to_be_visible(timeout=15_000)
    expect(said(page, "Trans-Java").first).to_be_visible()
    phone.shot("history-wide-dark")


def test_stats_share_period_and_local_records_offline(new_owner: NewOwner) -> None:
    phone = new_owner("light", width=390)
    _seed_history(phone)
    page = phone.page
    phone.open("/stats")
    phone.button("Last 6 months").click()
    phone.button("All time").click()
    expect(said(page, "Need another reading").first).to_be_visible(timeout=15_000)
    eventually(lambda: "main.dart" in page.evaluate(KEPT))
    phone.context.set_offline(True)
    phone.button("Costs").click()
    expect(said(page, "745,000").first).to_be_visible()
    phone.button("Energy").click()
    expect(said(page, "250,000").first).to_be_visible()
    expect(said(page, "Fuel economy").first).to_be_visible()
    phone.button("Maintenance").click()
    expect(said(page, "325,000").first).to_be_visible()
    expect(phone.button("All time")).to_be_visible()
    phone.context.set_offline(False)
