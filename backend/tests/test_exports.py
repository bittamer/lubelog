import csv
import io
import json
import re
from datetime import UTC, date
from decimal import Decimal
from pathlib import Path
from typing import Any
from urllib.parse import urlencode
from uuid import UUID, uuid4, uuid5

import pytest
from django.utils import timezone

from apps.accounts.models import User
from apps.analytics import export_words as words
from apps.analytics.costs import cost_report
from apps.analytics.history import entries
from apps.analytics.periods import DateSpan
from apps.analytics.spreadsheet import Cell, harmless, write_csv
from apps.attachments.models import Attachment
from apps.garages.models import Garage, GarageMembership, Role
from apps.records.models import (
    ChargingDetail,
    ExpenseDetail,
    FuelDetail,
    MaintenanceDetail,
    NoteDetail,
    Record,
    WorkItem,
)
from apps.vehicles.models import Vehicle

from . import test_records as records
from .conftest import Browser
from .test_maintenance import visit
from .test_records import SignIn, reading, readings, timeline

garage, vehicle, mine = records.garage, records.vehicle, records.mine
sign_in, budi = records.sign_in, records.budi
pytestmark = pytest.mark.django_db

ROOT = Path(__file__).parents[2]
CASES = json.loads((ROOT / "fixtures/calculations/export_selection.json").read_text())
SPACE = UUID("3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0046")
JAKARTA = {"time_zone": "Asia/Jakarta"}


def known(name: str) -> str:
    return str(uuid5(SPACE, name))


def table(response: Any, delimiter: str = ",") -> list[dict[str, str]]:
    assert response.status_code == 200, response.content
    text = response.content.decode("utf-8")
    assert text.startswith("\ufeff")
    return list(csv.DictReader(io.StringIO(text[1:], newline=""), delimiter=delimiter))


def history(browser: Browser, garage: Garage, **filters: Any) -> Any:
    return browser.get(f"garages/{garage.pk}/exports/history/?{urlencode(filters, doseq=True)}")


def stats(browser: Browser, garage: Garage, dataset: str, **filters: Any) -> Any:
    query = urlencode({"dataset": dataset, "period": "all_time", **filters})
    return browser.get(f"garages/{garage.pk}/exports/stats/?{query}")


@pytest.fixture
def example(garage: Garage, sari: User) -> Garage:
    """The shared records, saved directly because some are older than their vehicle."""
    vehicles = {}
    for row in CASES["vehicles"]:
        vehicles[row["id"]] = Vehicle.objects.create(
            id=known(row["id"]),
            garage=garage,
            name=row["name"],
            vehicle_class="car",
            powertrain="plug_in_hybrid",
            purchased_at=row.get("purchased_at"),
            archived_at=row.get("archived_at"),
        )
    details: dict[str, Any] = {
        "expense": ExpenseDetail,
        "fuel": FuelDetail,
        "charging": ChargingDetail,
        "note": NoteDetail,
    }
    for row in CASES["records"]:
        record = Record.objects.create(
            garage=garage,
            vehicle=vehicles[row["vehicle"]],
            author=sari,
            client_id=known(row["id"]),
            record_type=row["type"],
            occurred_at=row["at"],
            description=row.get("description", ""),
            notes=row.get("notes", ""),
            total_amount=row["amount"],
            currency=row.get("currency", "IDR") if row["amount"] is not None else "",
        )
        for name, model in details.items():
            if name in row:
                model.objects.create(record=record, **row[name])
        if shop := row.get("maintenance"):
            items = shop["items"]
            detail = MaintenanceDetail.objects.create(
                record=record, **{key: shop[key] for key in ("category", "workshop", "tags")}
            )
            for position, item in enumerate(items):
                WorkItem.objects.create(visit=detail, position=position, **item)
    return garage


# Which records are in a file


@pytest.mark.parametrize("case", CASES["history"], ids=lambda case: case["name"])
def test_history_exports_what_the_app_shows(
    mine: Browser, example: Garage, case: dict[str, Any]
) -> None:
    lists = ("types", "maintenance_categories", "expense_categories", "tags")
    filters = {key: case[key] for key in (*lists, "search", "fuel_grade", "start", "end")
               if key in case}  # fmt: skip
    if "vehicle" in case:
        filters["vehicle_id"] = known(case["vehicle"])
    language = case.get("language", "en")
    rows = table(
        history(mine, example, language=language, **filters), ";" if language == "id" else ","
    )
    column = "ID catatan" if language == "id" else "Record ID"
    assert [row[column] for row in rows] == [known(name) for name in case["expected"]]


@pytest.mark.parametrize("case", CASES["costs"], ids=lambda case: case["name"])
def test_costs_count_what_the_app_counts(
    mine: Browser, example: Garage, case: dict[str, Any]
) -> None:
    filters = {"active_only": case.get("active_only", False)}
    span = None
    if "start" in case:
        filters |= {"period": "custom", "start": case["start"], "end": case["end"]}
        span = DateSpan(date.fromisoformat(case["start"]), date.fromisoformat(case["end"]))
    rows = table(stats(mine, example, "costs", **filters))
    assert [row["Record ID"] for row in rows] == [known(name) for name in case["expected"]]
    total = sum((Decimal(row["Amount"]) for row in rows), Decimal(0))
    assert total == Decimal(case["costs"][2] or 0)

    vehicles = {
        v.pk: v
        for v in example.vehicles.all()
        if not (case.get("active_only") and v.archived_at)
    }  # fmt: skip
    report = cost_report(entries(example), vehicles, "IDR", span, UTC)
    assert report.span is not None
    assert [report.span.start.isoformat(), report.span.end.isoformat()] == case["span"]
    assert [None if c is None else format(c.normalize(), "f") for c in report.costs] == case[
        "costs"
    ]
    assert report.other_currency is case["other_currency"]
    found = {
        "vehicles": {str(key): group.amount for key, group in report.vehicles.items()},
        "categories": {
            expense or kind: g.amount for (kind, expense), g in report.categories.items()
        },
    }
    assert found["vehicles"] == {known(k): Decimal(v) for k, v in case["vehicles"].items()}
    assert found["categories"] == {k: Decimal(v) for k, v in case["categories"].items()}
    assert [g.amount for g in report.periods.values()] == [Decimal(p) for p in case["periods"]]

    results = table(stats(mine, example, "costs", content="results", **filters))
    whole = [row for row in results if row["Measure"] == "Total cost"]
    assert [row["Value"] for row in whole] == ([case["costs"][2]] if case["costs"][2] else [])
    for section, group in (("By vehicle", "vehicles"), ("By category", "categories")):
        amounts = [row["Value"] for row in results if row["Section"] == section]
        assert amounts == list(case[group].values())


def test_days_follow_the_owners_calendar(mine: Browser, garage: Garage, vehicle: Vehicle) -> None:
    # Half past midnight on New Year's Day in Jakarta is still last year in UTC.
    mine.post(readings(garage), reading(vehicle, occurred_at="2025-12-31T17:30:15Z"))
    (row,) = table(history(mine, garage, start="2026-01-01", **JAKARTA))
    assert (row["Date"], row["Time"], row["Time zone"]) == (
        "2026-01-01",
        "00:30:15",
        "Asia/Jakarta",
    )
    assert table(history(mine, garage, start="2026-01-01")) == []
    rows = table(
        stats(mine, garage, "distance", period="custom", start="2026-01-01", end="2026-01-31",
              **JAKARTA)
    )  # fmt: skip
    assert len(rows) == 1


def test_removed_records_are_in_no_file(mine: Browser, example: Garage) -> None:
    Record.objects.filter(client_id=known("oil")).update(deleted_at=timezone.now())
    for response in (history(mine, example), stats(mine, example, "costs")):
        assert known("oil") not in {row["Record ID"] for row in table(response)}
    assert (
        "Oil change" not in mine.http.get(f"/print/garages/{example.pk}/history/").content.decode()
    )


# What a row says


def test_values_and_units_stay_as_entered(mine: Browser, garage: Garage, vehicle: Vehicle) -> None:
    body = {
        "client_id": str(uuid4()),
        "vehicle_id": str(vehicle.pk),
        "occurred_at": "2026-12-28T02:30:00Z",
        "total_amount": "61.375",
        "currency": "IDR",
        "fuel": {"unit": "gallon", "volume": "12.345678", "unit_price": "4.971300", "fill": "full",
                 "missed": True, "grade": "95", "station": "Shell"},
        "reading": {"entered_value": "18742.5", "entered_unit": "mi"},
    }  # fmt: skip
    assert mine.post(timeline(garage) + "fuel/", body).status_code == 201
    (row,) = table(history(mine, garage, **JAKARTA))
    filled = {key: value for key, value in row.items() if value}
    assert filled == {
        "Date": "2026-12-28",
        "Time": "09:30:00",
        "Time zone": "Asia/Jakarta",
        "Vehicle": "XSR 155",
        "Type": "Fuel",
        "Amount": "61.375",
        "Currency": "IDR",
        "Odometer": "18742.5",
        "Odometer unit": "mi",
        "Fuel volume": "12.345678",
        "Fuel unit": "US gal",
        "Fuel unit price": "4.9713",
        "Fuel grade": "95",
        "Station": "Shell",
        "Tank after fill-up": "Full",
        "Missed a previous fill-up": "Yes",
        "Record ID": body["client_id"],
    }


def test_missing_is_blank_and_free_is_zero(mine: Browser, example: Garage) -> None:
    amounts = {row["Record ID"]: row["Amount"] for row in table(history(mine, example))}
    assert amounts[known("brakes")] == ""
    assert amounts[known("free-charge")] == "0"
    assert amounts[known("oil")] == "325000.5"


def test_an_indonesian_spreadsheet_reads_the_numbers(mine: Browser, example: Garage) -> None:
    response = history(mine, example, language="id")
    rows = {row["ID catatan"]: row for row in table(response, ";")}
    oil = rows[known("oil")]
    # A point would group thousands there and turn 325000.500 into 325 million.
    assert (oil["Jumlah"], oil["Mata uang"]) == ("325000,5", "IDR")
    assert (oil["Jenis"], oil["Kategori"], oil["Tanggal"]) == ("Perawatan", "Servis", "2026-07-05")
    assert rows[known("fuel")]["Volume BBM"] == "19,23"
    results = table(stats(mine, example, "costs", content="results", language="id"), ";")
    assert {"Ukuran": "Biaya total", "Nilai": "590000,5"}.items() <= results[2].items()


def test_special_characters_survive(mine: Browser, garage: Garage, vehicle: Vehicle) -> None:
    notes = 'Kata "bagus", koma; titik koma\nbaris kedua 🚗 Ñandú 東京'
    Vehicle.objects.filter(pk=vehicle.pk).update(name='Ibu\'s "Avanza", 2022; é')
    mine.post(readings(garage), reading(vehicle, notes=notes))
    for language, delimiter in (("en", ","), ("id", ";")):
        (row,) = table(history(mine, garage, language=language), delimiter)
        values = list(row.values())
        assert notes in values
        assert 'Ibu\'s "Avanza", 2022; é' in values


@pytest.mark.parametrize(
    "text",
    [
        "=1+1",
        "+62 812",
        "-5",
        "@SUM(A1)",
        " =1+1",
        "\t=1",
        "\tx",
        "\r=1",
        "\n=1",
        "\uff1d1+1",
        "\u00a0=1",
    ],
)
def test_text_never_becomes_a_formula(text: str) -> None:
    assert harmless(text) == "'" + text
    content = write_csv(["A"], [[text]], "en").decode("utf-8-sig")
    assert next(iter(list(csv.reader(io.StringIO(content, newline="")))[1:])) == ["'" + text]


def test_ordinary_text_and_numbers_are_left_alone() -> None:
    for text in ("", "Oil = good", "10W-40", "a@b.example", "'quoted"):
        assert harmless(text) == text
    row: list[Cell] = [Decimal("-0.50"), Decimal("1E+3"), 0, None, date(2026, 1, 2)]
    assert write_csv(["A"], [row], "en").decode("utf-8-sig") == (
        '"A"\r\n"-0.5","1000","0","","2026-01-02"\r\n'
    )


def test_every_text_an_owner_writes_is_made_harmless(
    mine: Browser, garage: Garage, vehicle: Vehicle, sari: User
) -> None:
    bad = "=HYPERLINK(1)"
    Vehicle.objects.filter(pk=vehicle.pk).update(name=bad)
    body = visit(
        vehicle,
        description=bad,
        notes=bad,
        maintenance={"category": "service", "workshop": bad, "tags": [bad],
                     "items": [{"description": bad, "amount": "5"}]},
    )  # fmt: skip
    body.update(currency="IDR")
    assert mine.post(timeline(garage) + "maintenance/", body).status_code == 201
    fuel = {
        "client_id": str(uuid4()), "vehicle_id": str(vehicle.pk), "currency": "IDR",
        "occurred_at": "2026-12-28T02:30:00Z", "total_amount": "5",
        "fuel": {"unit": "litre", "volume": "1", "unit_price": "5", "grade": bad, "station": bad},
    }  # fmt: skip
    assert mine.post(timeline(garage) + "fuel/", fuel).status_code == 201
    expense = {
        "client_id": str(uuid4()), "vehicle_id": str(vehicle.pk), "currency": "IDR",
        "occurred_at": "2026-12-28T02:30:00Z", "total_amount": "5",
        "expense": {"category": "other", "label": bad},
    }  # fmt: skip
    assert mine.post(timeline(garage) + "expenses/", expense).status_code == 201
    attach(Record.objects.get(client_id=body["client_id"]), sari, bad)
    responses = [history(mine, garage)]
    for dataset in ("costs", "energy", "distance", "maintenance"):
        for content in ("records", "results"):
            responses.append(stats(mine, garage, dataset, content=content, task=bad))
    seen = 0
    for response in responses:
        for row in table(response):
            for cell in row.values():
                assert not re.match(r"\s*[=+@-]", cell)
                seen += cell.startswith("'=")
    assert seen > 12


def test_more_records_need_no_more_queries(
    mine: Browser, example: Garage, sari: User, django_assert_max_num_queries: Any
) -> None:
    oil = Record.objects.get(client_id=known("oil"))
    for number in range(30):
        copy = Record.objects.create(
            garage=example, vehicle=oil.vehicle, author=sari, client_id=uuid4(),
            record_type="maintenance", occurred_at=oil.occurred_at, description=f"Visit {number}",
        )  # fmt: skip
        detail = MaintenanceDetail.objects.create(record=copy, category="service")
        WorkItem.objects.create(visit=detail, position=0, description="Filter")
        attach(copy, sari, "invoice.pdf")
    with django_assert_max_num_queries(12):
        assert len(table(history(mine, example))) == 39
    with django_assert_max_num_queries(12):
        assert mine.http.get(f"/print/garages/{example.pk}/history/").status_code == 200
    for dataset in ("costs", "energy", "distance", "maintenance"):
        with django_assert_max_num_queries(20):
            assert stats(mine, example, dataset, content="results").status_code == 200


# Files


def attach(record: Record, author: User, name: str) -> Attachment:
    return Attachment.objects.create(
        garage=record.garage, client_id=uuid4(), vehicle=record.vehicle, record=record,
        kind="pdf", name=name, file="garages/x/attachments/secret-path.pdf", size=9, author=author,
    )  # fmt: skip


def test_files_are_named_but_never_opened(
    mine: Browser, example: Garage, sari: User, budi: User, sign_in: SignIn
) -> None:
    oil = Record.objects.get(client_id=known("oil"))
    kept = attach(oil, sari, "invoice-4471.pdf")
    Attachment.objects.create(garage=example, client_id=uuid4(), removed_at=timezone.now())
    export = history(mine, example)
    page = mine.http.get(f"/print/garages/{example.pk}/history/")
    names = {row["Record ID"]: row["Files"] for row in table(export)}
    assert names[known("oil")] == "invoice-4471.pdf"
    assert [name for name in names.values() if name] == ["invoice-4471.pdf"]
    for answer in (export, page):
        text = answer.content.decode()
        assert "invoice-4471.pdf" in text
        assert "secret-path" not in text
        assert str(kept.client_id) not in text
    # Knowing the name opens nothing for somebody else.
    content = f"garages/{example.pk}/attachments/{kept.client_id}/content/"
    assert sign_in(budi).get(content).status_code == 404


def test_related_records_are_named_only_while_they_exist(
    mine: Browser, example: Garage, vehicle: Vehicle
) -> None:
    oil = Record.objects.get(client_id=known("oil"))
    NoteDetail.objects.filter(record__client_id=known("squeak")).update(related=oil)
    (row,) = table(history(mine, example, types=["note"]))
    assert row["Related record ID"] == known("oil")
    Record.objects.filter(pk=oil.pk).update(deleted_at=timezone.now())
    (row,) = table(history(mine, example, types=["note"]))
    assert row["Related record ID"] == ""


# Who may have a file


def test_only_members_get_files(
    mine: Browser, example: Garage, budi: User, owner: User, sign_in: SignIn
) -> None:
    pages = [
        f"/api/v1/garages/{example.pk}/exports/history/",
        f"/api/v1/garages/{example.pk}/exports/stats/?dataset=costs",
        f"/print/garages/{example.pk}/history/",
    ]
    stranger, administrator, visitor = sign_in(budi), sign_in(owner), Browser()
    for page in pages:
        assert stranger.http.get(page).status_code == 404
        assert administrator.http.get(page).status_code == 404
        answer = mine.http.get(page)
        assert answer.status_code == 200
        assert answer["Cache-Control"] == "no-store"
    assert [visitor.http.get(page).status_code for page in pages] == [401, 401, 302]
    assert visitor.http.get(pages[2])["Location"] == "/sign-in"
    # A viewer sees everything and may take it along.
    GarageMembership.objects.create(garage=example, user=budi, role=Role.VIEWER)
    assert [stranger.http.get(page).status_code for page in pages] == [200, 200, 200]


def test_another_garages_vehicle_is_not_found(
    mine: Browser, example: Garage, budi: User, sign_in: SignIn
) -> None:
    from apps.garages.services import ensure_personal_garage

    foreign = records.add_vehicle(ensure_personal_garage(budi), "Private")
    for vehicle_id in (foreign.pk, uuid4()):
        assert history(mine, example, vehicle_id=vehicle_id).status_code == 404
        assert stats(mine, example, "costs", vehicle_id=vehicle_id).status_code == 404
        page = f"/print/garages/{example.pk}/history/?vehicle_id={vehicle_id}"
        assert mine.http.get(page).status_code == 404


@pytest.mark.parametrize(
    "bad",
    [
        {"time_zone": "Mars/Olympus"},
        {"time_zone": "../../etc/passwd"},
        {"types": ["purchase"]},
        {"start": "2026-02-01", "end": "2026-01-01"},
        {"start": "yesterday"},
        {"language": "fr"},
        {"vehicle_id": "x"},
    ],
)
def test_an_unknown_filter_is_refused(mine: Browser, example: Garage, bad: dict[str, Any]) -> None:
    assert history(mine, example, **bad).status_code == 400
    page = f"/print/garages/{example.pk}/history/?{urlencode(bad, doseq=True)}"
    assert mine.http.get(page).status_code == 400


def test_stats_refuse_what_they_do_not_know(mine: Browser, example: Garage) -> None:
    for filters in ({"period": "custom"}, {"time_zone": "Mars/Olympus"}, {"content": "pdf"}):
        assert stats(mine, example, "costs", **filters).status_code == 400
    assert stats(mine, example, "everything").status_code == 400


# Nothing to export


def test_an_empty_selection_has_only_headings(mine: Browser, garage: Garage) -> None:
    responses = [history(mine, garage, search="nothing")]
    for dataset in ("costs", "energy", "distance", "maintenance"):
        for content in ("records", "results"):
            responses.append(stats(mine, garage, dataset, content=content))
    for response in responses:
        assert table(response) == []
        assert response["Content-Type"] == "text/csv; charset=utf-8"
        assert response["Content-Disposition"].startswith('attachment; filename="odometrix-')
        # The app recognizes an empty file by its only line.
        assert response.content.count(b"\r\n") == 1
    page = mine.http.get(f"/print/garages/{garage.pk}/history/").content.decode()
    assert "No records match this selection." in page
    assert "<table" not in page


# The results of Stats


def drive(browser: Browser, garage: Garage, vehicle: Vehicle) -> None:
    """Two full tanks 500 km apart, a service between them and a year of readings around it."""
    for day, km, fuel in (("2026-07-01", "1000", "30"), ("2026-07-31", "1500", "25")):
        body = {
            "client_id": str(uuid4()), "vehicle_id": str(vehicle.pk), "currency": "IDR",
            "occurred_at": f"{day}T00:00:00Z", "total_amount": str(int(fuel) * 10000),
            "fuel": {"unit": "litre", "volume": fuel, "unit_price": "10000", "fill": "full",
                     "grade": "Pertamax"},
            "reading": {"entered_value": km, "entered_unit": "km"},
        }  # fmt: skip
        assert browser.post(timeline(garage) + "fuel/", body).status_code == 201
    for day, km in (("2026-07-11", "1200"), ("2026-07-21", "1300")):
        body = visit(
            vehicle, occurred_at=f"{day}T00:00:00Z", description="Oil change",
            reading={"entered_value": km, "entered_unit": "km"},
        )  # fmt: skip
        body.update(total_amount="50000", currency="IDR")
        assert browser.post(timeline(garage) + "maintenance/", body).status_code == 201
    after = reading(vehicle, occurred_at="2026-08-31T00:00:00Z", entered_value="1810")
    assert browser.post(readings(garage), after).status_code == 201


JULY = {"period": "custom", "start": "2026-07-01", "end": "2026-07-31"}


def values(rows: list[dict[str, str]], section: str) -> dict[str, tuple[str, str]]:
    return {r["Measure"]: (r["Value"], r["Unit"]) for r in rows if r["Section"] == section}


def test_results_agree_with_the_other_analytics(
    mine: Browser, garage: Garage, vehicle: Vehicle
) -> None:
    drive(mine, garage, vehicle)
    api = f"garages/{garage.pk}/analytics"
    query = urlencode(JULY)

    distance = mine.get(f"{api}/distance/?{query}").json()
    rows = table(stats(mine, garage, "distance", content="results", **JULY))
    # Ten kilometres on the last day are estimated from the reading a month later.
    assert values(rows, "Total") == {"Distance": ("510", "km")}
    assert distance["distance_km"] == "510.0"
    assert rows[0]["Remark"] == "Estimated at the edge of the period"
    behind = table(stats(mine, garage, "distance", **JULY))
    assert {r["Record ID"] for r in behind} == {r["client_id"] for r in distance["readings"]}
    assert behind[0]["Reading status"] == "Outside the period, used to estimate"
    assert (behind[-2]["Distance since last reading"], behind[-2]["Distance unit"]) == ("200", "km")

    rows = table(stats(mine, garage, "costs", content="results", **JULY))
    total = values(rows, "Total")
    assert total["Total cost"] == ("650000", "IDR")
    assert total["Total cost per distance"] == ("1274.509804", "IDR/km")
    assert total["Energy cost per distance"] == ("1078.431373", "IDR/km")

    fuel = mine.get(f"{api}/fuel/?{query}").json()[0]
    rows = table(stats(mine, garage, "energy", content="results", **JULY))
    assert values(rows, "Full-tank interval") == {
        "Distance": ("500", "km"),
        "Fuel": ("25", "L"),
        "Fuel economy": ("20", "km/L"),
    }
    assert Decimal(fuel["intervals"][0]["distance_km"]) == 500
    assert values(rows, "Average unit price") == {"Average unit price": ("10000", "IDR/L")}
    assert values(rows, "By vehicle")["Energy cost"] == ("550000", "IDR")

    care = mine.get(f"{api}/maintenance/?{query}&task=oil%20change").json()
    rows = table(stats(mine, garage, "maintenance", content="results", task="oil change", **JULY))
    assert values(rows, "Total") == {
        "Visits": ("2", ""),
        "Recorded spending": ("100000", "IDR"),
    }
    assert care["total"] == "100000.000"
    assert values(rows, "By vehicle")["Distance since last visit"] == ("200", "km")
    behind = table(stats(mine, garage, "maintenance", task="oil change", **JULY))
    assert [r["Days since previous visit"] for r in behind] == ["10", ""]
    assert [r["Distance since previous visit"] for r in behind] == ["100", ""]
    assert table(stats(mine, garage, "maintenance", task="brakes", **JULY)) == []


def test_results_use_the_owners_units(mine: Browser, garage: Garage, vehicle: Vehicle) -> None:
    drive(mine, garage, vehicle)
    units = {"content": "results", "distance_unit": "mi", "volume_unit": "gallon", **JULY}
    interval = values(table(stats(mine, garage, "energy", **units)), "Full-tank interval")
    assert interval == {
        "Distance": ("310.685596", "mi"),
        "Fuel": ("6.604301", "US gal"),
        "Fuel economy": ("47.042917", "mi/US gal"),
    }
    # What was entered keeps its own unit.
    rows = table(stats(mine, garage, "energy", **{**units, "content": "records"}))
    assert {(r["Odometer unit"], r["Fuel unit"]) for r in rows} == {("km", "L")}


def test_a_rate_needs_distance_for_the_whole_period(
    mine: Browser, garage: Garage, vehicle: Vehicle
) -> None:
    drive(mine, garage, vehicle)
    longer = {**JULY, "end": "2026-12-31"}
    rows = table(stats(mine, garage, "costs", content="results", **longer))
    assert set(values(rows, "Total")) == {"Energy cost", "Running cost", "Total cost"}


# The printable page


def test_the_page_shows_the_selection(mine: Browser, example: Garage) -> None:
    query = urlencode(
        {"vehicle_id": known("avanza"), "types": "maintenance", "start": "2026-07-01",
         "end": "2026-07-31", "theme": "dark", **JAKARTA}
    )  # fmt: skip
    answer = mine.http.get(f"/print/garages/{example.pk}/history/?{query}")
    page = answer.content.decode()
    assert answer["Content-Type"] == "text/html; charset=utf-8"
    assert '<html lang="en" data-theme="dark">' in page
    for text in (
        "<h1>Avanza</h1>",
        "Jul 1, 2026 \u2013 Jul 31, 2026",
        "<dd>Maintenance</dd>",
        "<dd>1</dd>",
        "IDR\u00a0325,000.5",
        "Service · Oil change",
        "Chain tensioning IDR\u00a040,000 · Bengkel Utama · #Routine · #warranty",
        "Synthetic 10W-40",
        "Asia/Jakarta",
        'href="/history"',
    ):
        assert text in page, text
    assert "Brake pads" not in page
    assert "Pertamax" not in page


def test_the_page_in_indonesian_for_an_archived_vehicle(mine: Browser, example: Garage) -> None:
    query = urlencode({"vehicle_id": known("vario"), "language": "id"})
    page = mine.http.get(f"/print/garages/{example.pk}/history/?{query}").content.decode()
    assert '<html lang="id">' in page
    for text in ("Riwayat kendaraan", "Perbaikan · Brake pads", "IDR\u00a022.000", "10 Okt 2026"):
        assert text in page, text
    assert f'href="/vehicles/{known("vario")}/history"' in page


def test_currencies_are_never_added_together(mine: Browser, example: Garage) -> None:
    page = mine.http.get(f"/print/garages/{example.pk}/history/").content.decode()
    assert "IDR\u00a0606,000.5" in page
    assert "USD\u00a020" in page


def test_the_page_runs_nothing_an_owner_wrote(
    mine: Browser, garage: Garage, vehicle: Vehicle
) -> None:
    mine.post(readings(garage), reading(vehicle, notes="<script>alert(1)</script>"))
    page = mine.http.get(f"/print/garages/{garage.pk}/history/").content.decode()
    assert "<script>alert" not in page
    assert "&lt;script&gt;alert(1)" in page


def test_a_missing_print_page_is_not_the_app(mine: Browser) -> None:
    for path in ("/print/", "/print/garages/x/history/"):
        assert mine.http.get(path).status_code == 404


# Words


def test_names_are_the_ones_the_app_shows() -> None:
    keys: dict[str, dict[str, str]] = {
        "TYPES": {"reading": "odometer", "maintenance": "maintenance", "fuel": "fuel",
                  "charging": "charging", "expense": "expense", "note": "note"},
        "VISITS": {"service": "visitService", "repair": "visitRepair", "upgrade": "visitUpgrade"},
        "EXPENSES": {
            "insurance": "expenseInsurance", "registration_tax": "expenseRegistrationTax",
            "parking": "expenseParking", "tolls": "expenseTolls",
            "washing_detailing": "expenseWashing", "accessories": "expenseAccessories",
            "fines": "expenseFines", "other": "expenseOther",
        },
        "PLACES": {"home": "chargeHome", "workplace": "chargeWork", "public": "chargePublic",
                   "other": "chargeOther"},
        "FILLS": {"unknown": "fillUnknown", "partial": "fillPartial", "full": "fillFull"},
    }  # fmt: skip
    for language in ("en", "id"):
        path = ROOT / f"frontend/lib/core/l10n/arb/strings_{language}.arb"
        app: dict[str, str] = json.loads(path.read_text())
        for table_name, names in keys.items():
            said = getattr(words, table_name)[language]
            assert said == {value: app[key] for value, key in names.items()}
