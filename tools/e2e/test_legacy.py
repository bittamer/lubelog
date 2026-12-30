"""Import a LubeLogger installation as an operator does, then find its history in the app."""

import re
import shutil
from collections.abc import Callable
from pathlib import Path

import pytest
from phone import ORIGIN, Phone, compose, eventually, said
from playwright.sync_api import expect
from test_attachments import attached, content, file_row, ink
from test_vehicles import garage_id

NewOwner = Callable[..., Phone]
SOURCE = Path(__file__).resolve().parents[2] / "fixtures" / "legacy" / "primary" / "data"
CHOICES = (
    "--class", "1=car", "2=motorcycle", "3=motorcycle", "4=car", "5=car",
    "--purchased", "3=2022-08-17", "--meter-replaced", "2=2024-05-18",
    "--currency", "IDR", "--distance-unit", "km", "--fuel-unit", "litre",
)  # fmt: skip


@pytest.fixture
def source(tmp_path: Path) -> Path:
    """The container runs as its own user, who may not read a private checkout."""
    copy = tmp_path / "lubelogger"
    shutil.copytree(SOURCE, copy)
    for path in [tmp_path, copy, *copy.rglob("*")]:
        path.chmod(0o755 if path.is_dir() else 0o644)
    return copy


def import_for(phone: Phone, source: Path) -> str:
    owners = [f"{number}={phone.username}" for number in range(1, 6)]
    return compose(
        "run", "--rm", "--no-deps", "-T", "--volume", f"{source}:/legacy:ro", "worker",
        "python", "manage.py", "import_legacy", "--litedb", "/legacy/cartracker.db",
        "--media", "/legacy", "--installation", phone.username, "--vehicle", *owners, *CHOICES,
    )  # fmt: skip


@pytest.mark.parametrize("theme", ["light", "dark"])
def test_an_imported_invoice_and_its_receipt_open_in_history(
    new_owner: NewOwner, source: Path, theme: str
) -> None:
    phone = new_owner(theme)
    page = phone.page
    assert "Imported: vehicles 5, records 548, files 6, photos 0." in import_for(phone, source)
    assert "Imported: vehicles 0, records 0, files 0, photos 0." in import_for(phone, source)

    phone.open("/history")
    phone.enter(re.compile("^Search history"), "Servis 30.000")
    row = page.get_by_role("button", name=re.compile("Servis 30.000 km"))
    expect(row).to_have_count(1, timeout=30_000)
    row.click()
    expect(page.get_by_role("heading", name="Service", exact=True)).to_be_visible()
    for text in ("1,240,000", "Oli mesin", "Filter oli", "Kampas rem", "Jasa"):
        expect(said(page, text).first).to_be_visible()
    phone.shot(f"legacy-invoice-{theme}")
    file_row(phone, "Invoice 30000 km.pdf").click()
    expect(phone.button("Save a copy")).to_be_visible()
    eventually(lambda: ink(page) > 0.0005)
    phone.shot(f"legacy-receipt-{theme}")
    with page.expect_download() as download:
        phone.button("Save a copy").click()
    originals = {path.read_bytes() for path in (source / "documents").iterdir()}
    [invoice] = [pdf for pdf in originals if b"Synthetic receipt: Invoice 30000 km" in pdf]
    assert download.value.path().read_bytes() == invoice
    receipts = attached(phone)
    assert len(receipts) == 6
    for file in receipts:
        data = content(phone, file["client_id"]).body()
        assert data in originals
        assert f"Synthetic receipt: {Path(file['name']).stem}".encode() in data

    # The first reading of the new odometer, and the distance across both of them.
    garage = f"{ORIGIN}/api/v1/garages/{garage_id(phone)}"
    vehicles = page.request.get(f"{garage}/vehicles/").json()["vehicles"]
    [xsr] = [vehicle["id"] for vehicle in vehicles if vehicle["name"] == "Yamaha XSR 155"]
    distance = page.request.get(f"{garage}/vehicles/{xsr}/distance/").json()
    assert distance["complete"]
    phone.open("/history")
    phone.enter(re.compile("^Search history"), "New meter 0")
    replaced = page.get_by_role("button", name=re.compile("Odometer replaced|New meter 0"))
    expect(replaced.first).to_be_visible(timeout=30_000)
    replaced.first.click()
    expect(page.get_by_role("heading", name="Odometer reading")).to_be_visible()
    phone.shot(f"legacy-meter-{theme}")
    # The key emoji in a note triggers Flutter's local fallback. Keep unrelated errors visible.
    emoji = "fallback-fonts/notocoloremoji/"
    if any(emoji in text and "404" in text for text in phone.console):
        phone.console[:] = [
            text
            for text in phone.console
            if emoji not in text
            and not text.startswith(
                "Could not find a set of Noto fonts to display all missing characters."
            )
        ]
