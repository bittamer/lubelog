"""Attach receipts and documents in the running installation, with the browser's own files."""

import base64
import re
import zlib
from collections.abc import Callable
from typing import Any

import pytest
from phone import ORIGIN, PASSWORD, Phone, compose, eventually, pending, said, status
from playwright.sync_api import Locator, Page, Route, expect
from test_capture import KEPT, STORED, drums, open_form, records, type_reading
from test_vehicles import add_through_api, garage_id

NewOwner = Callable[..., Phone]
UPLOADS = re.compile(r"/attachments/[0-9a-f-]{36}/$")


def png(width: int, height: int, color: bytes = b"\xfb\xf9\xf3") -> bytes:
    """A receipt of stripes, written by hand because this environment has no image library."""

    def chunk(kind: bytes, data: bytes) -> bytes:
        check = zlib.crc32(kind + data).to_bytes(4)
        return len(data).to_bytes(4) + kind + data + check

    size = width.to_bytes(4) + height.to_bytes(4) + bytes([8, 2, 0, 0, 0])
    plain, print_ = b"\0" + color * width, b"\0" + b"\x2a\x28\x25" * width
    pixels = zlib.compress(b"".join(print_ if y % 24 < 6 else plain for y in range(height)))
    end = chunk(b"IEND", b"")
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", size) + chunk(b"IDAT", pixels) + end


def pdf(*pages: str, padding: int = 0) -> bytes:
    """A real PDF with one line of text on each page, in a font every reader has to bring."""
    count = len(pages)
    kids = " ".join(f"{4 + 2 * i} 0 R" for i in range(count))
    objects = [
        "<</Type/Catalog/Pages 2 0 R>>",
        f"<</Type/Pages/Count {count}/Kids[{kids}]>>",
        "<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>",
    ]
    for i, text in enumerate(pages):
        content = f"BT /F1 36 Tf 60 700 Td ({text}) Tj ET 60 640 400 24 re f"
        objects += [
            f"<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents {5 + 2 * i} 0 R"
            "/Resources<</Font<</F1 3 0 R>>>>>>",
            f"<</Length {len(content)}>>stream\n{content}\nendstream",
        ]
    out, places = b"%PDF-1.7\n%" + b"\xe2" * padding + b"\n", []
    for number, body in enumerate(objects, 1):
        places.append(len(out))
        out += f"{number} 0 obj\n{body}\nendobj\n".encode()
    table = "".join(f"{place:010} 00000 n \n" for place in places)
    size = len(objects) + 1
    end = f"xref\n0 {size}\n0000000000 65535 f \n{table}trailer\n<</Size {size}/Root 1 0 R>>\n"
    return out + f"{end}startxref\n{len(out)}\n%%EOF\n".encode()


INVOICE = pdf("INVOICE 4471", "Page two")
Files = list[tuple[str, bytes]]
RECEIPT_AND_INVOICE: Files = [("nota.png", png(600, 1200)), ("invoice.pdf", INVOICE)]


def choose(phone: Phone, files: Files, button: str = "Choose files") -> None:
    control = phone.button(button)
    control.scroll_into_view_if_needed()
    with phone.page.expect_file_chooser() as chooser:
        control.click()
    assert chooser.value.is_multiple() is (button == "Choose files")
    chooser.value.set_files(
        [
            {"name": name, "mimeType": "application/octet-stream", "buffer": content}
            for name, content in files
        ]
    )


def attached(phone: Phone) -> list[dict[str, Any]]:
    url = f"{ORIGIN}/api/v1/garages/{garage_id(phone)}/attachments/"
    found: list[dict[str, Any]] = phone.context.request.get(url).json()["attachments"]
    return found


def content(phone: Phone, client_id: str) -> Any:
    url = f"{ORIGIN}/api/v1/garages/{garage_id(phone)}/attachments/{client_id}/content/"
    return phone.context.request.get(url)


def on_disk(phone: Phone) -> list[str]:
    folder = f"/media/garages/{garage_id(phone)}/attachments"
    script = f"test ! -d {folder} || find {folder} -type f"
    return compose("exec", "-T", "worker", "sh", "-c", script).split()


def on_device(page: Page) -> dict[str, int]:
    """Attachment files in the browser's private storage, which are not the database's."""
    return {n: s for n, s in page.evaluate(STORED).items() if n.startswith("files-")}


def file_row(phone: Phone, name: str) -> Locator:
    return phone.page.get_by_role("button", name=re.compile(rf"^{re.escape(name)}\s"))


def remove_button(phone: Phone, name: str) -> Locator:
    return phone.button(f"Remove {name}")


def ink(page: Page) -> float:
    """How much of the middle of the screen is dark. A page that was not drawn has none."""
    shot = base64.b64encode(page.screenshot()).decode()
    script = """async data => {
      const image = new Image();
      image.src = 'data:image/png;base64,' + data;
      await image.decode();
      const canvas = new OffscreenCanvas(image.width, image.height);
      const pen = canvas.getContext('2d');
      pen.drawImage(image, 0, 0);
      const side = Math.round(image.width * .1), top = Math.round(image.height * .15);
      const width = image.width - 2 * side, height = image.height * .6;
      const { data: pixels } = pen.getImageData(side, top, width, height);
      let dark = 0, light = 0;
      for (let i = 0; i < pixels.length; i += 4) {
        if (pixels[i] < 70) dark++;
        if (pixels[i] > 235) light++;
      }
      return light < pixels.length / 4 / 3 ? 0 : dark / (pixels.length / 4);
    }"""
    found: float = page.evaluate(script, shot)
    return found


@pytest.fixture
def rider(new_owner: NewOwner) -> Callable[..., Phone]:
    """An owner with one motorcycle, whose ID is `phone.vehicle`."""

    def create(*arguments: object, path: str = "/", **options: object) -> Phone:
        phone = new_owner(*arguments, **options)
        phone.vehicle = add_through_api(phone, "XSR 155", "motorcycle", "combustion")
        phone.open(path)
        # The page before may still hold the database for a moment. The app then tries again after
        # five seconds.
        expect(said(phone.page, "No odometer reading yet")).to_be_visible(timeout=15_000)
        return phone

    return create


# Safari and Firefox run the second one, compiled to JavaScript instead of WebAssembly.
@pytest.mark.parametrize("renderer", ["", "?renderer=canvaskit"])
def test_a_receipt_and_a_pdf_travel_with_their_reading(rider: NewOwner, renderer: str) -> None:
    phone = rider("light", path=f"/{renderer}")
    page = phone.page
    open_form(phone)
    type_reading(phone, "18742")
    choose(phone, [*RECEIPT_AND_INVOICE, ("notes.docx", b"PK\x03\x04")])
    expect(said(page, "isn’t a photo or a PDF").first).to_be_visible()
    choose(phone, [("extra.png", png(300, 300))], button="Take photo")
    for name in ("nota.png", "invoice.pdf", "extra.png"):
        expect(file_row(phone, name)).to_be_visible()

    # Looking at one and dropping another keeps the form.
    file_row(phone, "nota.png").click()
    expect(phone.button("Save a copy")).to_be_visible()
    eventually(lambda: ink(page) > 0.05)
    page.go_back()
    remove_button(phone, "extra.png").click()
    expect(file_row(phone, "extra.png")).to_have_count(0)
    phone.shot(f"files-form{renderer[1:]}")
    phone.button("Save reading").click()
    expect(drums(phone, "18,742")).to_be_visible()

    eventually(lambda: len(attached(phone)) == 2)
    [record] = records(phone)
    photo, invoice = sorted(attached(phone), key=lambda file: file["kind"])
    assert {photo["record_client_id"], invoice["record_client_id"]} == {record["client_id"]}
    assert (photo["name"], invoice["name"]) == ("nota.jpg", "invoice.pdf")
    # The PDF is the original. The photo keeps its size, because it was small enough to read.
    assert content(phone, invoice["client_id"]).body() == INVOICE
    stored = content(phone, photo["client_id"])
    assert stored.headers["content-type"] == "image/jpeg"
    assert stored.headers["cache-control"] == "no-store"
    assert stored.headers["content-disposition"].startswith("attachment")
    assert stored.body()[:3] == b"\xff\xd8\xff"
    assert len(on_disk(phone)) == 2

    phone.button("History").click()
    page.get_by_role("button", name=re.compile("2 files")).click()
    expect(page.get_by_role("heading", name="Odometer reading")).to_be_visible()
    expect(pending(page)).to_have_count(0)
    phone.shot(f"files-record{renderer[1:]}")
    file_row(phone, "invoice.pdf").click()
    expect(said(page, "Page 1 of 2")).to_be_visible()
    eventually(lambda: ink(page) > 0.005)
    phone.shot(f"files-pdf{renderer[1:]}")
    phone.button("Next page").click()
    expect(said(page, "Page 2 of 2")).to_be_visible()
    with page.expect_download() as download:
        phone.button("Save a copy").click()
    assert download.value.suggested_filename == "invoice.pdf"
    assert download.value.path().read_bytes() == INVOICE
    phone.button("Close").click()

    # Removing one asks first and leaves the other.
    remove_button(phone, "nota.jpg").click()
    expect(said(page, "Remove “nota.jpg” for good?").first).to_be_visible()
    phone.button("Remove").click()
    expect(file_row(phone, "nota.jpg")).to_have_count(0)
    assert [file["client_id"] for file in attached(phone)] == [invoice["client_id"]]
    assert content(phone, photo["client_id"]).status == 404
    assert len(on_disk(phone)) == 1
    eventually(lambda: len(on_device(page)) == 1)


def test_an_interrupted_upload_is_finished_after_a_restart_with_one_file(rider: NewOwner) -> None:
    phone = rider(intercepts=True)
    page = phone.page
    needed = ("sqlite3.", "drift_worker.", "main.dart", "skwasm.wasm", "pdf.js", "pdf.worker.js")
    eventually(lambda: all(name in page.evaluate(KEPT) for name in needed))
    phone.context.set_offline(True)
    open_form(phone)
    type_reading(phone, "18742")
    choose(phone, RECEIPT_AND_INVOICE)
    phone.button("Save reading").click()
    expect(page.get_by_role("group", name="Saved on this device", exact=True).first).to_be_visible()
    assert len(on_device(page)) == 2
    phone.button("History").click()
    expect(page.get_by_role("button", name="Sync: 3 waiting")).to_be_visible()

    # Offline the PDF opens too. What draws it was kept with the app.
    page.get_by_role("button", name=re.compile("2 files")).click()
    phone.shot("files-offline-record")
    file_row(phone, "invoice.pdf").click()
    expect(said(page, "Page 1 of 2")).to_be_visible()
    page.go_back()
    expect(file_row(phone, "invoice.pdf")).to_be_visible()

    # The first upload reaches the server, but the connection drops before its answer. The second
    # never gets out. Then the app is closed.
    sent: list[str] = []

    def interrupt(route: Route) -> None:
        if route.request.method != "PUT":
            route.continue_()
            return
        sent.append(route.request.url)
        if len(sent) == 1:
            route.fetch()  # The server has committed by the time this returns.
        route.abort("connectionreset")

    page.route(UPLOADS, interrupt)
    phone.context.set_offline(False)
    eventually(lambda: len(attached(phone)) == 1)
    page.close()
    assert len(on_disk(phone)) == 1

    phone.page = page = phone.context.new_page()
    again: list[tuple[str, int]] = []
    page.on(
        "response",
        lambda answer: (
            again.append((answer.request.url, answer.status))
            if answer.request.method == "PUT"
            else None
        ),
    )
    phone.open("/history")
    eventually(lambda: len(attached(phone)) == 2)
    expect(pending(page)).to_have_count(0, timeout=15_000)
    expect(page.get_by_role("button", name=re.compile("^Sync:"))).to_have_count(0)
    assert sent[0] in {url for url, _ in again}, "sent again under the same ID"
    assert {answer for _, answer in again} == {200}
    assert len({url for url, _ in again}) == 2
    assert len(records(phone)) == 1
    assert len(attached(phone)) == len(on_disk(phone)) == 2
    [invoice] = [file for file in attached(phone) if file["kind"] == "pdf"]
    assert content(phone, invoice["client_id"]).body() == INVOICE
    phone.console.clear()  # The failed requests are this test's own doing.


def test_documents_of_a_vehicle_go_one_by_one_and_all_with_the_vehicle(rider: NewOwner) -> None:
    phone = rider()
    page, vehicle = phone.page, phone.vehicle
    phone.open(f"/vehicles/{vehicle}")
    choose(phone, [*RECEIPT_AND_INVOICE, ("polis.pdf", pdf("Insurance"))])
    eventually(lambda: len(attached(phone)) == 3)
    assert {(f["vehicle_id"], f["record_client_id"]) for f in attached(phone)} == {(vehicle, None)}
    phone.shot("files-vehicle")

    # Another browser of the same owner starts with none of the files, then keeps what it opened.
    other = phone.context.browser.new_context(  # type: ignore[union-attr]
        viewport={"width": 393, "height": 852}, storage_state=phone.context.storage_state()
    )
    second = Phone(other, other.new_page(), username=phone.username)
    second.open(f"/vehicles/{vehicle}")
    expect(file_row(second, "polis.pdf")).to_be_visible()
    assert on_device(second.page) == {}
    file_row(second, "polis.pdf").click()
    expect(second.button("Save a copy")).to_be_visible()
    eventually(lambda: len(on_device(second.page)) == 1)
    second.page.go_back()

    remove_button(phone, "polis.pdf").click()
    phone.button("Remove").click()
    expect(file_row(phone, "polis.pdf")).to_have_count(0)
    assert sorted(file["name"] for file in attached(phone)) == ["invoice.pdf", "nota.jpg"]
    assert len(on_disk(phone)) == 2
    # The other browser learns of it and drops its own copy.
    second.page.reload()
    second.ready()
    expect(file_row(second, "invoice.pdf")).to_be_visible()
    expect(file_row(second, "polis.pdf")).to_have_count(0)
    eventually(lambda: on_device(second.page) == {})
    other.close()

    phone.button("Delete permanently").click()
    phone.button("Delete XSR 155 permanently").click()
    expect(page).to_have_url(f"{ORIGIN}/vehicles")
    assert attached(phone) == []
    assert on_disk(phone) == []
    eventually(lambda: on_device(page) == {})


@pytest.mark.parametrize("renderer", ["", "?renderer=canvaskit"])
def test_full_storage_keeps_the_form_its_files_and_earlier_work(
    rider: NewOwner, renderer: str
) -> None:
    phone = rider(path=f"/{renderer}", intercepts=True)
    page = phone.page
    # Something that waits here and must survive.
    page.route(UPLOADS, lambda route: route.abort())
    open_form(phone)
    type_reading(phone, "18000")
    choose(phone, [("earlier.pdf", INVOICE)])
    phone.button("Save reading").click()
    expect(drums(phone, "18,000")).to_be_visible()
    [earlier] = on_device(page)

    open_form(phone)
    type_reading(phone, "18742")
    large = pdf("Large", padding=6_000_000)
    choose(phone, [("large.pdf", large), ("invoice.pdf", INVOICE)])
    # Room for the reading and the small file, not for the large one.
    used = page.evaluate("navigator.storage.estimate().then(found => found.usage)")
    devtools = phone.context.new_cdp_session(page)
    devtools.send(
        "Storage.overrideQuotaForOrigin", {"origin": ORIGIN, "quotaSize": used + 3_000_000}
    )
    for _ in range(2):
        phone.button("Save reading").click()
        expect(phone.button("Saving…")).to_have_count(0, timeout=15_000)
        expect(said(page, "couldn’t store the reading and its files").first).to_be_visible()
    phone.shot(f"files-storage-full{renderer[1:]}")
    expect(page.get_by_role("group", name="Saved on this device", exact=True)).to_have_count(0)
    expect(page.get_by_role("textbox", name="Reading")).to_have_value("18742")
    for name in ("large.pdf", "invoice.pdf"):
        expect(file_row(phone, name)).to_be_visible()
    assert list(on_device(page)) == [earlier], "nothing is left of the failed save"

    # Without the large file it fits. Both readings and both files arrive.
    remove_button(phone, "large.pdf").click()
    phone.button("Save reading").click()
    expect(drums(phone, "18,742")).to_be_visible()
    devtools.send("Storage.overrideQuotaForOrigin", {"origin": ORIGIN})
    page.unroute(UPLOADS)
    page.reload()
    phone.ready()
    eventually(lambda: len(attached(phone)) == 2)
    assert {file["name"] for file in attached(phone)} == {"earlier.pdf", "invoice.pdf"}
    assert len(records(phone)) == 2
    assert all(content(phone, f["client_id"]).body() == INVOICE for f in attached(phone))
    phone.console.clear()


def test_files_are_private(rider: NewOwner, new_owner: NewOwner) -> None:
    phone = rider()
    page, vehicle = phone.page, phone.vehicle
    phone.open(f"/vehicles/{vehicle}")
    choose(phone, [("invoice.pdf", INVOICE)])
    eventually(lambda: len(attached(phone)) == 1)
    base = f"/api/v1/garages/{garage_id(phone)}/attachments/"
    one = f"{base}{attached(phone)[0]['client_id']}/"
    assert status(phone, f"{one}content/") == 200
    listing = compose("exec", "-T", "worker", "stat", "-c", "%a %U", *on_disk(phone))
    assert listing.split() == ["600", "odometrix"]

    stranger = new_owner()
    for path in (base, f"{one}content/"):
        assert status(stranger, path) == 404
    # The first account runs the installation, which opens no garage.
    administrator = phone.context.browser.new_context()  # type: ignore[union-attr]
    api = administrator.request
    assert api.get(f"{ORIGIN}{one}content/").status == 401
    token = api.get(f"{ORIGIN}/api/v1/auth/session/").json()["csrf_token"]
    signed_in = api.post(
        f"{ORIGIN}/api/v1/auth/login/",
        data={"username": "owner", "password": PASSWORD},
        headers={"X-CSRFToken": token},
    ).json()
    assert signed_in["user"]["is_administrator"] is True
    headers = {"X-CSRFToken": signed_in["csrf_token"]}
    assert api.get(f"{ORIGIN}{one}content/").status == 404
    assert api.delete(f"{ORIGIN}{one}", headers=headers).status == 404
    upload = {
        "vehicle_id": vehicle,
        "file": {"name": "x.pdf", "mimeType": "application/pdf", "buffer": INVOICE},
    }
    assert api.put(f"{ORIGIN}{one}", multipart=upload, headers=headers).status == 404
    administrator.close()

    page.reload()
    phone.ready()
    phone.refusals_expected = True  # A poll may still be under way.
    phone.sign_out()
    assert status(phone, f"{one}content/") == 401
    shown = "url => fetch(url).then(answer => answer.status)"
    assert page.evaluate(shown, f"{one}content/") == 401, "no copy in the browser's cache either"
