import io
import threading
from collections.abc import Callable
from pathlib import Path
from typing import Any
from uuid import UUID, uuid4

import pytest
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import IntegrityError, connection, transaction
from django.db.models import ProtectedError
from django.utils import timezone
from PIL import Image, ImageDraw
from rest_framework.exceptions import APIException, PermissionDenied

from apps.accounts.models import User
from apps.attachments import files, services
from apps.attachments.models import Attachment
from apps.garages.models import Garage, Role
from apps.garages.services import ensure_personal_garage
from apps.records.models import Record
from apps.vehicles.models import Vehicle
from apps.vehicles.photos import clean_photo
from apps.vehicles.services import set_archived

from .conftest import PASSWORD, Browser

pytestmark = pytest.mark.django_db

SignIn = Callable[[User], Browser]
# A comment, a title and a place, all of which must survive.
INVOICE = (
    b"%PDF-1.7\n%\xe2\xe3\xcf\xd3\n1 0 obj\n<</Title(Invoice 4471)/GPS(-6.914744,107.609810)>>\n"
    b"endobj\ntrailer\n<</Info 1 0 R>>\n%%EOF\n"
)


@pytest.fixture
def sign_in(new_browser: Callable[[], Browser]) -> SignIn:
    def enter(user: User) -> Browser:
        browser = new_browser()
        assert browser.login(user.username).status_code == 200
        return browser

    return enter


@pytest.fixture
def garage(sari: User) -> Garage:
    return ensure_personal_garage(sari)


@pytest.fixture
def vehicle(garage: Garage) -> Vehicle:
    return add_vehicle(garage, "XSR 155")


@pytest.fixture
def record(vehicle: Vehicle, sari: User) -> Record:
    return add_record(vehicle, sari)


@pytest.fixture
def mine(sari: User, garage: Garage, sign_in: SignIn) -> Browser:
    return sign_in(sari)


@pytest.fixture
def budi(db: None) -> User:
    return User.objects.create_user("budi", PASSWORD)


def add_vehicle(garage: Garage, name: str) -> Vehicle:
    return Vehicle.objects.create(
        garage=garage, name=name, vehicle_class="motorcycle", powertrain="combustion"
    )


def add_record(vehicle: Vehicle, author: User) -> Record:
    return Record.objects.create(
        garage=vehicle.garage,
        vehicle=vehicle,
        record_type="reading",
        occurred_at=timezone.now(),
        author=author,
        client_id=uuid4(),
    )


def path(garage: Garage, client_id: Any = None) -> str:
    base = f"garages/{garage.pk}/attachments/"
    return base if client_id is None else f"{base}{client_id}/"


def file(content: bytes = INVOICE, name: str = "invoice.pdf") -> SimpleUploadedFile:
    return SimpleUploadedFile(name, content)


def upload(browser: Browser, vehicle: Vehicle, client_id: Any, **more: Any) -> Any:
    fields = {"file": file(), "vehicle_id": str(vehicle.pk), **more}
    return browser.upload(path(vehicle.garage, client_id), **fields)


def picture(size: tuple[int, int] = (64, 40), kind: str = "JPEG", **options: Any) -> bytes:
    out = io.BytesIO()
    Image.new(options.pop("mode", "RGB"), size, "orange").save(out, kind, **options)
    return out.getvalue()


def stored(media: Path) -> list[Path]:
    return [entry for entry in media.rglob("*") if entry.is_file()]


def content(browser: Browser, garage: Garage, client_id: Any) -> Any:
    return browser.get(f"{path(garage, client_id)}content/")


def listed(browser: Browser, garage: Garage) -> list[str]:
    return [entry["client_id"] for entry in browser.get(path(garage)).json()["attachments"]]


# Storing


def test_a_pdf_on_a_vehicle_stays_exactly_as_it_was(
    mine: Browser, garage: Garage, vehicle: Vehicle, sari: User, media: Path
) -> None:
    client_id = str(uuid4())
    response = upload(mine, vehicle, client_id)
    assert response.status_code == 200
    saved = response.json()
    assert saved == {
        "client_id": client_id,
        "vehicle_id": str(vehicle.pk),
        "record_client_id": None,
        "kind": "pdf",
        "name": "invoice.pdf",
        "size": len(INVOICE),
        "author_id": str(sari.pk),
        "created_at": saved["created_at"],
    }
    assert mine.get(path(garage)).json() == {"attachments": [saved], "removed": []}
    [on_disk] = stored(media)
    assert on_disk.read_bytes() == INVOICE
    assert on_disk.stat().st_mode & 0o777 == 0o600
    assert on_disk.parent == media / "garages" / str(garage.pk) / "attachments"
    assert "invoice" not in on_disk.name and client_id not in on_disk.name

    answer = content(mine, garage, client_id)
    assert b"".join(answer.streaming_content) == INVOICE
    assert answer["Content-Type"] == "application/pdf"
    assert answer["Content-Disposition"] == 'attachment; filename="invoice.pdf"'
    assert answer["Cache-Control"] == "no-store"
    assert answer["X-Content-Type-Options"] == "nosniff"


def test_a_receipt_belongs_to_its_record(
    mine: Browser, garage: Garage, vehicle: Vehicle, record: Record
) -> None:
    client_id = uuid4()
    response = upload(mine, vehicle, client_id, record_client_id=str(record.client_id))
    assert response.status_code == 200
    assert response.json()["record_client_id"] == str(record.client_id)
    assert Attachment.objects.get().record == record


def test_a_photo_loses_its_location_and_turns_upright(
    mine: Browser, garage: Garage, vehicle: Vehicle
) -> None:
    exif = Image.Exif()
    exif[0x0112] = 6  # Taken with the phone turned.
    exif[0x010F] = "Synthetic Phones"
    exif.get_ifd(0x8825).update({1: "S", 2: (6.0, 54.0, 53.0), 3: "E", 4: (107.0, 36.0, 35.0)})
    client_id = uuid4()
    source = picture((80, 40), exif=exif)
    assert b"Synthetic Phones" in source
    saved = upload(mine, vehicle, client_id, file=file(source, "IMG_0042.JPG")).json()
    assert (saved["kind"], saved["name"]) == ("image", "IMG_0042.jpg")
    answer = content(mine, garage, client_id)
    assert answer["Content-Type"] == "image/jpeg"
    body = b"".join(answer.streaming_content)
    assert len(body) == saved["size"]
    assert b"Synthetic Phones" not in body and b"Exif" not in body
    with Image.open(io.BytesIO(body)) as image:
        assert image.size == (40, 80)
        assert not image.getexif()


@pytest.mark.parametrize(("size", "edge"), [((880, 9000), 9000), ((4032, 3024), 3265)])
def test_fine_print_stays_legible(
    mine: Browser, garage: Garage, vehicle: Vehicle, size: tuple[int, int], edge: int
) -> None:
    """Strokes a few pixels wide, as phones photograph receipts, keep most of their contrast."""

    def print_on(paper: Image.Image) -> bytes:
        draw = ImageDraw.Draw(paper)
        for x in range(0, paper.width, 8):
            draw.line([(x + 1, 0), (x + 1, paper.height)], fill="black", width=4)
        out = io.BytesIO()
        paper.save(out, "JPEG", quality=95, subsampling=0)
        return out.getvalue()

    def contrast(photo: bytes) -> int:
        with Image.open(io.BytesIO(photo)) as image:
            middle = image.convert("L").crop(
                (image.width // 4, image.height // 2, image.width // 2, image.height // 2 + 20)
            )
            low, high = middle.getextrema()
            assert isinstance(low, int) and isinstance(high, int)
            return high - low

    source = print_on(Image.new("RGB", size, "white"))
    client_id = uuid4()
    assert upload(mine, vehicle, client_id, file=file(source, "receipt.jpg")).status_code == 200
    body = b"".join(content(mine, garage, client_id).streaming_content)
    with Image.open(io.BytesIO(body)) as image:
        assert max(image.size) == pytest.approx(edge, abs=2)
        assert image.width * image.height <= files.MAX_STORED_PIXELS
    assert contrast(body) > 200
    if size == (880, 9000):  # What a vehicle's own photo goes through would lose the print.
        assert contrast(clean_photo(file(source))) < 100


@pytest.mark.parametrize(
    ("given", "kept"),
    [
        ("../../etc/nota\x00 servis.pdf", "nota servis.pdf"),
        ("C:\\Users\\Sari\\STNK.PDF", "STNK.pdf"),
        ("\u202efdp.exe", "fdp.pdf"),
        (".pdf", "file.pdf"),
        ("n" * 300 + ".pdf", "n" * 116 + ".pdf"),
        ("Faktur Pajak №7.pdf", "Faktur Pajak №7.pdf"),
    ],
)
def test_names_are_for_people_only(
    vehicle: Vehicle, sari: User, garage: Garage, media: Path, given: str, kept: str
) -> None:
    sent = file()
    sent._name = given  # type: ignore[attr-defined]  # Django would clean it first.
    saved = services.add_attachment(
        garage, actor=sari, client_id=uuid4(), vehicle_id=vehicle.pk, upload=sent
    )
    assert saved.name == kept
    assert stored(media)[0].parent.name == "attachments"


@pytest.mark.parametrize(
    "body",
    [
        b"",
        b"<html><script>alert(1)</script></html>",
        b"<html>%PDF-1.7 hidden behind a page</html>",
        b"<svg xmlns='http://www.w3.org/2000/svg'/>",
        picture(kind="GIF"),
        picture()[:200],
        b"PK\x03\x04 a spreadsheet",
    ],
)
def test_anything_else_is_refused_whatever_it_claims(
    mine: Browser, vehicle: Vehicle, media: Path, body: bytes
) -> None:
    sent = SimpleUploadedFile("receipt.pdf", body, content_type="application/pdf")
    response = upload(mine, vehicle, uuid4(), file=sent)
    assert (response.status_code, response.json()["code"]) == (400, "unsupported_file")
    assert not Attachment.objects.exists() and stored(media) == []


def test_too_much_is_refused(
    mine: Browser, vehicle: Vehicle, media: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    from apps.operations import installation
    from apps.operations.models import InstallationSettings

    limit = installation.max_upload_bytes()
    exact = INVOICE.ljust(limit, b"\n")
    assert upload(mine, vehicle, uuid4(), file=file(exact)).status_code == 200
    for size in (limit + 1, limit + 200_000):
        response = upload(mine, vehicle, uuid4(), file=file(INVOICE.ljust(size, b"\n")))
        assert (response.status_code, response.json()["code"]) == (413, "file_too_large")
    InstallationSettings.objects.update_or_create(
        pk=InstallationSettings.ONLY, defaults={"attachment_max_mb": 1}
    )
    over = upload(mine, vehicle, uuid4(), file=file(INVOICE.ljust(1024 * 1024 + 1, b"\n")))
    assert (over.status_code, over.json()["code"]) == (413, "file_too_large")
    monkeypatch.setattr("apps.vehicles.photos.MAX_PIXELS", 100)
    response = upload(mine, vehicle, uuid4(), file=file(picture()))
    assert (response.status_code, response.json()["code"]) == (413, "file_too_large")
    assert len(stored(media)) == 1


def test_a_failed_write_leaves_neither_file_nor_attachment(
    mine: Browser, vehicle: Vehicle, media: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    def full(descriptor: int) -> None:
        raise OSError(28, "No space left on device")

    client_id = uuid4()
    mine.http.raise_request_exception = False
    with monkeypatch.context() as patch:
        patch.setattr("os.fsync", full)
        response = upload(mine, vehicle, client_id)
    # The app does not take this for a refusal, so the file keeps waiting on its device.
    assert (response.status_code, response.json()["code"]) == (500, "server_error")
    assert not Attachment.objects.exists() and stored(media) == []
    assert upload(mine, vehicle, client_id).status_code == 200


# Repeating


def test_repeating_an_upload_stores_one_file(
    mine: Browser, garage: Garage, vehicle: Vehicle, sari: User, media: Path
) -> None:
    client_id = uuid4()
    photo = picture((300, 200))
    first = upload(mine, vehicle, client_id, file=file(photo, "nota.jpg"))
    set_archived(vehicle, actor=sari, archived=True)
    again = upload(mine, vehicle, client_id, file=file(photo, "nota.jpg"))
    assert (first.status_code, again.status_code) == (200, 200)
    assert again.json() == first.json()
    assert Attachment.objects.count() == len(stored(media)) == 1


def test_the_same_id_for_something_else_is_a_conflict(
    mine: Browser, garage: Garage, vehicle: Vehicle, record: Record, media: Path
) -> None:
    client_id = uuid4()
    saved = upload(mine, vehicle, client_id).json()
    other = add_vehicle(garage, "Avanza")
    for response in (
        upload(mine, vehicle, client_id, file=file(INVOICE + b"\n")),
        upload(mine, vehicle, client_id, record_client_id=str(record.client_id)),
        upload(mine, other, client_id),
    ):
        assert (response.status_code, response.json()["code"]) == (409, "conflict")
    assert mine.get(path(garage)).json()["attachments"] == [saved]
    assert len(stored(media)) == 1


@pytest.mark.django_db(transaction=True)
def test_simultaneous_retries_store_one_file(
    garage: Garage, vehicle: Vehicle, sari: User, media: Path
) -> None:
    client_id = uuid4()
    made = together(
        *[
            lambda: services.add_attachment(
                garage, actor=sari, client_id=client_id, vehicle_id=vehicle.pk, upload=file()
            )
        ]
        * 4
    )
    assert len({attachment.pk for attachment in made}) == 1
    assert Attachment.objects.count() == len(stored(media)) == 1


@pytest.mark.django_db(transaction=True)
def test_removing_during_an_upload_always_wins(
    garage: Garage, vehicle: Vehicle, sari: User, media: Path
) -> None:
    for _ in range(8):
        client_id = uuid4()

        def add(client_id: UUID = client_id) -> object:
            try:
                return services.add_attachment(
                    garage, actor=sari, client_id=client_id, vehicle_id=vehicle.pk, upload=file()
                )
            except services.AttachmentRemoved as error:
                return error

        def remove(client_id: UUID = client_id) -> None:
            services.remove_attachment(garage, actor=sari, client_id=client_id)

        together(add, remove)
        assert Attachment.objects.get(client_id=client_id).removed_at is not None
        assert stored(media) == []


def together(*calls: Callable[[], Any]) -> list[Any]:
    """Run the calls at the same moment, each on a connection of its own."""
    barrier = threading.Barrier(len(calls))
    results: list[Any] = [None] * len(calls)

    def run(index: int) -> None:
        barrier.wait()
        try:
            results[index] = calls[index]()
        except Exception as error:
            results[index] = error
        finally:
            connection.close()

    threads = [threading.Thread(target=run, args=(index,)) for index in range(len(calls))]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    for result in results:
        if isinstance(result, Exception) and not isinstance(result, APIException):
            raise result
    return results


# Removing


@pytest.mark.django_db(transaction=True)
def test_removing_one_file_leaves_the_others_and_cannot_be_undone_by_a_late_upload(
    mine: Browser, garage: Garage, vehicle: Vehicle, media: Path
) -> None:
    gone, kept = str(uuid4()), str(uuid4())
    for client_id in (gone, kept):
        upload(mine, vehicle, client_id)
    for _ in range(2):
        assert mine.delete(path(garage, gone)).status_code == 204
    assert content(mine, garage, gone).status_code == 404
    body = mine.get(path(garage)).json()
    assert [entry["client_id"] for entry in body["attachments"]] == [kept]
    assert body["removed"] == [gone]
    assert len(stored(media)) == 1
    late = upload(mine, vehicle, gone)
    assert (late.status_code, late.json()["code"]) == (410, "attachment_removed")
    assert len(stored(media)) == 1
    row = Attachment.objects.get(client_id=gone)
    assert (row.name, row.vehicle, row.author, row.upload_sha256) == ("", None, None, "")


def test_a_file_can_be_removed_before_it_ever_arrives(
    mine: Browser, garage: Garage, vehicle: Vehicle, media: Path
) -> None:
    client_id = uuid4()
    assert mine.delete(path(garage, client_id)).status_code == 204
    assert upload(mine, vehicle, client_id).status_code == 410
    assert stored(media) == []


def test_a_failed_removal_keeps_the_file(
    mine: Browser, garage: Garage, vehicle: Vehicle, media: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    client_id = uuid4()
    upload(mine, vehicle, client_id)

    def fail(*args: object, **options: object) -> None:
        raise IntegrityError

    with monkeypatch.context() as patch:
        patch.setattr(Attachment, "save", fail)
        with pytest.raises(IntegrityError):
            mine.delete(path(garage, client_id))
    assert content(mine, garage, client_id).status_code == 200
    assert len(stored(media)) == 1


@pytest.mark.django_db(transaction=True)
def test_deleting_the_vehicle_deletes_its_files_and_no_others(
    mine: Browser, garage: Garage, vehicle: Vehicle, record: Record, media: Path
) -> None:
    other = add_vehicle(garage, "Avanza")
    receipt, document, kept = str(uuid4()), str(uuid4()), str(uuid4())
    upload(mine, vehicle, receipt, record_client_id=str(record.client_id))
    upload(mine, vehicle, document)
    upload(mine, other, kept)
    assert len(stored(media)) == 3
    assert mine.delete(f"garages/{garage.pk}/vehicles/{vehicle.pk}/").status_code == 204
    body = mine.get(path(garage)).json()
    assert [entry["client_id"] for entry in body["attachments"]] == [kept]
    # Other devices learn from this that their copies have to go.
    assert sorted(body["removed"]) == sorted([receipt, document])
    assert len(stored(media)) == 1
    assert not Record.objects.exists()
    assert upload(mine, vehicle, uuid4()).status_code == 404


@pytest.mark.django_db(transaction=True)
def test_a_refused_vehicle_deletion_keeps_its_files(
    mine: Browser, garage: Garage, vehicle: Vehicle, media: Path
) -> None:
    client_id = uuid4()
    upload(mine, vehicle, client_id)
    mine.age(reauthenticated_at=660)
    assert mine.delete(f"garages/{garage.pk}/vehicles/{vehicle.pk}/").status_code == 403
    assert content(mine, garage, client_id).status_code == 200
    assert len(stored(media)) == 1


def test_files_leave_with_a_deleted_record(
    mine: Browser, garage: Garage, vehicle: Vehicle, record: Record
) -> None:
    receipt, document = str(uuid4()), str(uuid4())
    owner = {"record_client_id": str(record.client_id)}
    upload(mine, vehicle, receipt, **owner)
    upload(mine, vehicle, document)
    assert listed(mine, garage) == [receipt, document]
    Record.objects.update(deleted_at=timezone.now())
    assert listed(mine, garage) == [document]
    assert content(mine, garage, receipt).status_code == 404
    assert upload(mine, vehicle, uuid4(), **owner).status_code == 404


# Whose files


def test_an_archived_vehicle_takes_no_new_files_but_shows_and_loses_its_own(
    mine: Browser, garage: Garage, vehicle: Vehicle, sari: User
) -> None:
    client_id = uuid4()
    upload(mine, vehicle, client_id)
    set_archived(vehicle, actor=sari, archived=True)
    response = upload(mine, vehicle, uuid4())
    assert (response.status_code, response.json()["code"]) == (409, "vehicle_archived")
    assert content(mine, garage, client_id).status_code == 200
    assert mine.delete(path(garage, client_id)).status_code == 204


def test_vehicles_and_records_from_elsewhere_are_not_found(
    mine: Browser, garage: Garage, vehicle: Vehicle, budi: User, media: Path
) -> None:
    theirs = add_vehicle(ensure_personal_garage(budi), "Vario")
    their_record = add_record(theirs, budi)
    other_record = add_record(add_vehicle(garage, "Avanza"), budi)
    where = path(garage, uuid4())
    for fields in (
        {"vehicle_id": str(theirs.pk)},
        {"vehicle_id": str(vehicle.pk), "record_client_id": str(their_record.client_id)},
        {"vehicle_id": str(vehicle.pk), "record_client_id": str(other_record.client_id)},
        {"vehicle_id": str(vehicle.pk), "record_client_id": str(uuid4())},
    ):
        assert mine.upload(where, file=file(), **fields).status_code == 404
    assert mine.upload(where, file=file(), vehicle_id="x").json()["field_errors"].keys() == {
        "vehicle_id"
    }
    assert stored(media) == []


@pytest.mark.parametrize("administrator", [False, True])
def test_strangers_and_administrators_cannot_tell_a_file_exists(
    mine: Browser,
    garage: Garage,
    vehicle: Vehicle,
    sign_in: SignIn,
    media: Path,
    administrator: bool,
) -> None:
    client_id = uuid4()
    upload(mine, vehicle, client_id)
    create = User.objects.create_superuser if administrator else User.objects.create_user
    stranger = sign_in(create("stranger", PASSWORD))
    unknown = uuid4()
    for one in (client_id, unknown):
        answers = [
            stranger.get(path(garage)),
            content(stranger, garage, one),
            upload(stranger, vehicle, one),
            stranger.delete(path(garage, one)),
        ]
        assert [answer.status_code for answer in answers] == [404] * 4
        assert {answer.json()["code"] for answer in answers} == {"not_found"}
    # Nor does the ID mean anything in the stranger's own garage.
    own = ensure_personal_garage(User.objects.get(username="stranger"))
    assert content(stranger, own, client_id).status_code == 404
    assert upload(stranger, add_vehicle(own, "Vario"), client_id).status_code == 200
    assert content(mine, garage, client_id).status_code == 200
    assert Attachment.objects.count() == len(stored(media)) == 2


@pytest.mark.parametrize("role", [Role.MEMBER, Role.VIEWER])
def test_members_manage_files_and_viewers_only_read(
    mine: Browser, garage: Garage, vehicle: Vehicle, budi: User, sign_in: SignIn, role: Role
) -> None:
    client_id = uuid4()
    upload(mine, vehicle, client_id)
    garage.memberships.create(user=budi, role=role)
    theirs = sign_in(budi)
    assert listed(theirs, garage) == [str(client_id)]
    assert content(theirs, garage, client_id).status_code == 200
    added = upload(theirs, vehicle, uuid4())
    removed = theirs.delete(path(garage, client_id))
    if role is Role.MEMBER:
        assert (added.status_code, removed.status_code) == (200, 204)
        return
    assert (added.status_code, removed.status_code) == (403, 403)
    assert added.json()["code"] == "permission_denied"
    assert listed(mine, garage) == [str(client_id)]
    # The services check for themselves.
    with pytest.raises(PermissionDenied):
        services.add_attachment(
            garage, actor=budi, client_id=uuid4(), vehicle_id=vehicle.pk, upload=file()
        )
    with pytest.raises(PermissionDenied):
        services.remove_attachment(garage, actor=budi, client_id=client_id)


def test_anonymous_requests_and_signed_out_sessions_are_refused(
    mine: Browser, garage: Garage, vehicle: Vehicle, browser: Browser, media: Path
) -> None:
    client_id = uuid4()
    upload(mine, vehicle, client_id)
    browser.session()
    mine.post("auth/logout/")
    for visitor in (browser, mine):
        answers = [
            visitor.get(path(garage)),
            content(visitor, garage, client_id),
            upload(visitor, vehicle, client_id),
            visitor.delete(path(garage, client_id)),
        ]
        assert [answer.status_code for answer in answers] == [401] * 4
    assert len(stored(media)) == 1


def test_changes_without_the_csrf_token_are_refused(
    mine: Browser, garage: Garage, vehicle: Vehicle, media: Path
) -> None:
    client_id = uuid4()
    upload(mine, vehicle, client_id)
    mine.token = "wrong"
    assert upload(mine, vehicle, uuid4()).json()["code"] == "csrf_failed"
    assert mine.delete(path(garage, client_id)).json()["code"] == "csrf_failed"
    assert len(stored(media)) == 1


def test_no_public_address_serves_the_file(
    mine: Browser, garage: Garage, vehicle: Vehicle, media: Path
) -> None:
    upload(mine, vehicle, uuid4())
    [on_disk] = stored(media)
    relative = on_disk.relative_to(media)
    for address in (f"/media/{relative}", f"/{relative}", f"/api/v1/{relative}"):
        assert mine.http.get(address).status_code == 404


def test_a_file_lost_from_the_disk_is_not_found(
    mine: Browser, garage: Garage, vehicle: Vehicle, media: Path
) -> None:
    client_id = uuid4()
    upload(mine, vehicle, client_id)
    stored(media)[0].unlink()
    assert content(mine, garage, client_id).status_code == 404


# What the database itself refuses


def test_the_database_keeps_attachments_whole(
    mine: Browser, garage: Garage, vehicle: Vehicle, record: Record
) -> None:
    client_id = uuid4()
    upload(mine, vehicle, client_id, record_client_id=str(record.client_id))
    row = Attachment.objects.filter(client_id=client_id)
    for change in (
        {"vehicle": None},
        {"file": ""},
        {"name": ""},
        {"kind": "svg"},
        {"size": 0},
        {"removed_at": timezone.now()},
    ):
        with pytest.raises(IntegrityError), transaction.atomic():
            row.update(**change)
    for owner in (vehicle, record):
        with pytest.raises(ProtectedError):
            owner.delete()
