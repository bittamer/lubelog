import io
from collections.abc import Callable
from datetime import date
from decimal import Decimal
from pathlib import Path
from typing import Any
from uuid import uuid4

import pytest
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import IntegrityError, transaction
from django.db.models import ProtectedError
from django.http import HttpRequest
from PIL import Image
from rest_framework.exceptions import PermissionDenied

from apps.accounts.models import User
from apps.garages.models import Garage, Role
from apps.garages.services import ensure_personal_garage
from apps.operations.models import InstallationSettings
from apps.vehicles import photos, services
from apps.vehicles.models import Vehicle

from .conftest import PASSWORD, Browser

pytestmark = pytest.mark.django_db

SignIn = Callable[[User], Browser]
POWERTRAINS = ["combustion", "hybrid", "plug_in_hybrid", "battery_electric"]
AVANZA: dict[str, Any] = {"name": "Avanza", "vehicle_class": "car", "powertrain": "combustion"}
DETAILS = {
    "make": "Toyota",
    "model": "Avanza 1.5 G",
    "year": 2022,
    "license_plate": "D 1482 AFK",
    "vin": "MHKAB1BY0NK000000",
    "fuel_tank_litres": "43.00",
    "battery_capacity_kwh": None,
    "notes": "Spare key with Ibu.\nTyres: 195/60 R16",
    "purchased_at": "2022-03-14",
    "purchase_price": "251900000.125",
    "purchase_odometer_km": 12,
    "sold_at": "2026-12-01",
    "sale_price": "178500000.000",
    "sale_odometer_km": 48612,
}
EMPTY = {
    name: "" if name in {"make", "model", "license_plate", "vin", "notes"} else None
    for name in DETAILS
}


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
    return Vehicle.objects.create(garage=garage, **AVANZA)


@pytest.fixture
def mine(sari: User, garage: Garage, sign_in: SignIn) -> Browser:
    return sign_in(sari)


@pytest.fixture
def budi(db: None) -> User:
    return User.objects.create_user("budi", PASSWORD)


@pytest.fixture
def admin(db: None) -> User:
    return User.objects.create_superuser("operator", PASSWORD)


def path(garage: Garage) -> str:
    return f"garages/{garage.pk}/vehicles/"


def one(vehicle: Vehicle) -> str:
    return f"garages/{vehicle.garage_id}/vehicles/{vehicle.pk}/"


def picture(kind: str = "JPEG", size: tuple[int, int] = (64, 40), **options: Any) -> bytes:
    out = io.BytesIO()
    Image.new(options.pop("mode", "RGB"), size, "orange").save(out, kind, **options)
    return out.getvalue()


def file(content: bytes, name: str = "photo.jpg") -> SimpleUploadedFile:
    return SimpleUploadedFile(name, content, content_type="image/jpeg")


def stored(media: Path) -> list[Path]:
    return [entry for entry in media.rglob("*") if entry.is_file()]


def snapshot(vehicle: Vehicle) -> Any:
    return Vehicle.objects.filter(pk=vehicle.pk).values().get()


# Creating and editing


@pytest.mark.parametrize("vehicle_class", ["car", "motorcycle"])
@pytest.mark.parametrize("powertrain", POWERTRAINS)
def test_a_name_class_and_powertrain_are_enough(
    mine: Browser, garage: Garage, vehicle_class: str, powertrain: str
) -> None:
    body = {"name": "  XSR 155 ", "vehicle_class": vehicle_class, "powertrain": powertrain}
    response = mine.post(path(garage), body)
    assert response.status_code == 201
    saved = response.json()
    assert (saved["name"], saved["vehicle_class"], saved["powertrain"]) == (
        "XSR 155",
        vehicle_class,
        powertrain,
    )
    assert saved["garage_id"] == str(garage.pk)
    # What was not supplied is missing, never zero.
    assert {name: saved[name] for name in DETAILS} == EMPTY
    assert saved["photo_version"] is saved["archived_at"] is None
    assert mine.get(path(garage)).json() == {"vehicles": [saved]}
    assert mine.get(f"{path(garage)}{saved['id']}/").json() == saved


@pytest.mark.parametrize(
    ("change", "field"),
    [
        ({"name": None}, "name"),
        ({"name": "   "}, "name"),
        ({"name": "x" * 81}, "name"),
        ({"vehicle_class": "truck"}, "vehicle_class"),
        ({"vehicle_class": ""}, "vehicle_class"),
        ({"powertrain": "steam"}, "powertrain"),
        ({"powertrain": None}, "powertrain"),
        ({"year": 1884}, "year"),
        ({"year": 2101}, "year"),
        ({"fuel_tank_litres": "-0.01"}, "fuel_tank_litres"),
        ({"battery_capacity_kwh": "-1"}, "battery_capacity_kwh"),
        ({"purchase_price": "-1"}, "purchase_price"),
        ({"purchase_price": "1.0001"}, "purchase_price"),
        ({"purchase_price": "NaN"}, "purchase_price"),
        ({"sale_price": "-0.001"}, "sale_price"),
        ({"purchase_odometer_km": -1}, "purchase_odometer_km"),
        ({"sale_odometer_km": -1}, "sale_odometer_km"),
        ({"sale_odometer_km": 2**31}, "sale_odometer_km"),
        ({"purchased_at": "2022-02-30"}, "purchased_at"),
        ({"purchased_at": "2022-03-14", "sold_at": "2022-03-13"}, "sold_at"),
        ({"notes": "x" * 5001}, "notes"),
        ({"submission_id": "again"}, "submission_id"),
    ],
)
def test_unusable_details_are_refused_and_named(
    mine: Browser, garage: Garage, change: dict[str, Any], field: str
) -> None:
    response = mine.post(path(garage), {**AVANZA, **change})
    assert response.status_code == 400
    assert response.json()["code"] == "invalid"
    assert list(response.json()["field_errors"]) == [field]
    assert not Vehicle.objects.exists()


@pytest.mark.parametrize("missing", ["name", "vehicle_class", "powertrain"])
def test_each_of_the_three_is_required(mine: Browser, garage: Garage, missing: str) -> None:
    body = {name: value for name, value in AVANZA.items() if name != missing}
    response = mine.post(path(garage), body)
    assert response.status_code == 400
    assert list(response.json()["field_errors"]) == [missing]


def test_optional_details_come_back_exactly(mine: Browser, garage: Garage) -> None:
    created = mine.post(path(garage), {**AVANZA, **DETAILS}).json()
    assert {name: created[name] for name in DETAILS} == DETAILS
    assert (created["purchase_currency"], created["sale_currency"]) == ("IDR", "IDR")
    saved = Vehicle.objects.get()
    assert saved.purchase_price == Decimal("251900000.125")
    assert saved.sold_at == date(2026, 12, 1)
    assert mine.get(one(saved)).json() == created


def test_an_edit_changes_only_what_it_sends_and_can_clear(mine: Browser, garage: Garage) -> None:
    created = mine.post(path(garage), {**AVANZA, **DETAILS}).json()
    saved = Vehicle.objects.get()
    changed = mine.patch(one(saved), {"name": "Avanza Ibu", "powertrain": "hybrid"}).json()
    assert changed["updated_at"] > created["updated_at"]
    expected = {**created, "name": "Avanza Ibu", "powertrain": "hybrid"}
    assert changed == {**expected, "updated_at": changed["updated_at"]}

    cleared = mine.patch(one(saved), EMPTY).json()
    assert {name: cleared[name] for name in DETAILS} == EMPTY
    assert (cleared["purchase_currency"], cleared["sale_currency"]) == ("", "")
    assert cleared["name"] == "Avanza Ibu"


def test_an_edit_is_checked_against_what_is_already_saved(mine: Browser, vehicle: Vehicle) -> None:
    assert mine.patch(one(vehicle), {"purchased_at": "2022-03-14"}).status_code == 200
    for body in ({"sold_at": "2022-03-13"}, {"name": "Sold", "sold_at": "2021-01-01"}):
        response = mine.patch(one(vehicle), body)
        assert (response.status_code, list(response.json()["field_errors"])) == (400, ["sold_at"])
    vehicle.refresh_from_db()
    assert (vehicle.name, vehicle.sold_at) == ("Avanza", None)
    # Selling on the day of purchase is allowed.
    assert mine.patch(one(vehicle), {"sold_at": "2022-03-14"}).status_code == 200


def test_a_price_keeps_the_currency_it_was_saved_in(
    mine: Browser, garage: Garage, vehicle: Vehicle
) -> None:
    mine.patch(one(vehicle), {"purchase_price": "100"})
    assert mine.patch(f"garages/{garage.pk}/", {"currency": "SGD"}).status_code == 200
    body = mine.patch(
        one(vehicle), {"purchase_price": "100.000", "sale_price": "0", "notes": "x"}
    ).json()
    assert (body["purchase_price"], body["purchase_currency"]) == ("100.000", "IDR")
    assert (body["sale_price"], body["sale_currency"]) == ("0.000", "SGD")
    body = mine.patch(one(vehicle), {"purchase_price": "101"}).json()
    assert body["purchase_currency"] == "SGD"


def test_repeating_a_submission_adds_one_vehicle(mine: Browser, garage: Garage) -> None:
    body = {**AVANZA, **DETAILS, "submission_id": str(uuid4())}
    first, second = (mine.post(path(garage), body) for _ in range(2))
    assert (first.status_code, second.status_code) == (201, 201)
    assert first.json() == second.json()
    assert "submission_id" not in first.json()
    mine.post(path(garage), {**body, "submission_id": str(uuid4())})
    mine.post(path(garage), AVANZA)
    mine.post(path(garage), AVANZA)
    assert Vehicle.objects.count() == 4


def test_a_submission_id_reveals_nothing_about_another_garage(
    mine: Browser, garage: Garage, budi: User, sign_in: SignIn
) -> None:
    body = {**AVANZA, "submission_id": str(uuid4())}
    first = mine.post(path(garage), body).json()
    second = sign_in(budi).post(path(ensure_personal_garage(budi)), {**body, "name": "Budi's"})
    assert (second.status_code, second.json()["name"]) == (201, "Budi's")
    assert second.json()["id"] != first["id"]


def test_only_vehicle_details_can_be_written(mine: Browser, vehicle: Vehicle, budi: User) -> None:
    before = snapshot(vehicle)
    body = {
        "id": str(uuid4()),
        "garage": str(ensure_personal_garage(budi).pk),
        "garage_id": str(ensure_personal_garage(budi).pk),
        "photo": "garages/other.jpg",
        "photo_version": str(uuid4()),
        "archived_at": "2026-01-01T00:00:00Z",
        "purchase_currency": "USD",
    }
    assert mine.patch(one(vehicle), body).status_code == 200
    after = snapshot(vehicle)
    assert {**after, "updated_at": None} == {**before, "updated_at": None}


def refused(constraint: str, write: Callable[[], object]) -> None:
    with pytest.raises(IntegrityError, match=constraint), transaction.atomic():
        write()


@pytest.mark.parametrize(
    ("constraint", "values"),
    [
        ("vehicles_named", {"name": ""}),
        ("vehicles_known_class", {"vehicle_class": "truck"}),
        ("vehicles_known_powertrain", {"powertrain": "steam"}),
        ("vehicles_plausible_year", {"year": 1884}),
        ("vehicles_fuel_tank_litres_not_negative", {"fuel_tank_litres": -1}),
        ("vehicles_battery_capacity_kwh_not_negative", {"battery_capacity_kwh": -1}),
        (
            "vehicles_purchase_price_not_negative",
            {"purchase_price": -1, "purchase_currency": "IDR"},
        ),
        ("vehicles_sale_price_not_negative", {"sale_price": -1, "sale_currency": "IDR"}),
        ("odometer_km", {"purchase_odometer_km": -1}),
        ("odometer_km", {"sale_odometer_km": -1}),
        ("vehicles_purchase_price_has_currency", {"purchase_price": 1}),
        ("vehicles_sale_price_has_currency", {"sale_currency": "IDR"}),
        (
            "vehicles_sold_after_purchase",
            {"purchased_at": date(2022, 1, 2), "sold_at": date(2022, 1, 1)},
        ),
    ],
)
def test_the_database_refuses_impossible_vehicles(
    vehicle: Vehicle, constraint: str, values: dict[str, Any]
) -> None:
    refused(constraint, lambda: Vehicle.objects.filter(pk=vehicle.pk).update(**values))


# Archive and deletion


def test_archiving_keeps_everything_and_hides_the_vehicle(mine: Browser, garage: Garage) -> None:
    created = mine.post(path(garage), {**AVANZA, **DETAILS}).json()
    other = mine.post(path(garage), {**AVANZA, "name": "Vario 125"}).json()
    vehicle = Vehicle.objects.get(pk=created["id"])
    mine.upload(f"{one(vehicle)}photo/", photo=file(picture()))
    before = mine.get(one(vehicle)).json()

    archived = mine.post(f"{one(vehicle)}archive/")
    assert archived.status_code == 200
    assert archived.json()["archived_at"] is not None
    ignored = {"archived_at": None, "updated_at": None}
    assert {**archived.json(), **ignored} == {**before, **ignored}
    assert mine.post(f"{one(vehicle)}archive/").json() == archived.json(), "repeating is harmless"

    assert mine.get(path(garage)).json() == {"vehicles": [other]}
    assert mine.get(f"{path(garage)}?include_archived=false").json() == {"vehicles": [other]}
    everything = mine.get(f"{path(garage)}?include_archived=true").json()["vehicles"]
    assert everything == [archived.json(), other]
    assert mine.get(f"{one(vehicle)}photo/").status_code == 200

    restored = mine.post(f"{one(vehicle)}unarchive/")
    assert {**restored.json(), "updated_at": None} == {**before, "updated_at": None}
    assert mine.post(f"{one(vehicle)}unarchive/").json() == restored.json()
    assert len(mine.get(path(garage)).json()["vehicles"]) == 2


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("archived", [False, True])
def test_permanent_deletion_waits_for_recent_proof(
    mine: Browser, garage: Garage, vehicle: Vehicle, media: Path, archived: bool
) -> None:
    other = mine.post(path(garage), {**AVANZA, "name": "Vario 125"}).json()
    mine.upload(f"{one(vehicle)}photo/", photo=file(picture()))
    if archived:
        mine.post(f"{one(vehicle)}archive/")
    before, files = snapshot(vehicle), stored(media)

    mine.age(reauthenticated_at=11 * 60)
    response = mine.delete(one(vehicle))
    assert (response.status_code, response.json()["code"]) == (403, "reauthentication_required")
    # A wrong password is no proof either.
    assert mine.post("auth/reauthenticate/", {"password": "wrong"}).status_code == 401
    assert mine.delete(one(vehicle)).status_code == 403
    assert snapshot(vehicle) == before
    assert stored(media) == files != []

    assert mine.post("auth/reauthenticate/", {"password": PASSWORD}).status_code == 200
    assert mine.delete(one(vehicle)).status_code == 204
    assert stored(media) == []
    assert mine.get(one(vehicle)).status_code == 404
    assert mine.delete(one(vehicle)).status_code == 404
    left = mine.get(f"{path(garage)}?include_archived=true").json()["vehicles"]
    assert [entry["id"] for entry in left] == [other["id"]]


@pytest.mark.django_db(transaction=True)
def test_a_failed_deletion_keeps_the_vehicle_and_its_photo(
    mine: Browser, vehicle: Vehicle, media: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    mine.upload(f"{one(vehicle)}photo/", photo=file(picture()))
    before, files = snapshot(vehicle), stored(media)

    def fail(*_: object) -> None:
        raise IntegrityError("late")

    monkeypatch.setattr(services, "_delete_after_commit", fail)
    with pytest.raises(IntegrityError):
        mine.delete(one(vehicle))
    assert snapshot(vehicle) == before
    assert stored(media) == files != []


@pytest.mark.parametrize("role", [Role.MEMBER, Role.VIEWER])
def test_recent_proof_does_not_let_anybody_else_delete(
    vehicle: Vehicle, budi: User, sign_in: SignIn, role: Role
) -> None:
    vehicle.garage.memberships.create(user=budi, role=role)
    response = sign_in(budi).delete(one(vehicle))
    assert (response.status_code, response.json()["code"]) == (403, "permission_denied")
    assert Vehicle.objects.filter(pk=vehicle.pk).exists()


def test_a_garage_with_vehicles_cannot_disappear(garage: Garage, vehicle: Vehicle) -> None:
    with pytest.raises(ProtectedError):
        garage.delete()


def test_permanent_deletion_also_removes_the_vehicles_records(
    mine: Browser, garage: Garage, vehicle: Vehicle
) -> None:
    from apps.records.models import ReadingDetail, Record

    posted = mine.post(
        f"garages/{garage.pk}/records/readings/",
        {
            "client_id": str(uuid4()),
            "vehicle_id": str(vehicle.pk),
            "occurred_at": "2026-12-29T07:05:00Z",
            "entered_value": "18742.0",
            "entered_unit": "km",
            "meter_change": "replacement",
            "meter_end_value": "48700",
        },
    )
    assert posted.status_code == 201
    assert Record.objects.filter(vehicle=vehicle).count() == 1
    assert ReadingDetail.objects.count() == 1

    assert mine.delete(one(vehicle)).status_code == 204
    assert not Vehicle.objects.filter(pk=vehicle.pk).exists()
    assert not Record.objects.exists()
    assert not ReadingDetail.objects.exists()


# Photos


def test_a_photo_is_stored_privately_and_served_to_members(
    mine: Browser, vehicle: Vehicle, budi: User, sign_in: SignIn, media: Path
) -> None:
    url = f"{one(vehicle)}photo/"
    assert mine.get(url).status_code == 404
    response = mine.upload(url, photo=file(picture(), "../../escape.php"))
    assert response.status_code == 200
    version = response.json()["photo_version"]
    [saved] = stored(media)
    assert saved.relative_to(media).as_posix() == (
        f"garages/{vehicle.garage_id}/vehicles/{vehicle.pk}/{version}.jpg"
    )
    assert saved.stat().st_mode & 0o777 == 0o600
    assert saved.parent.stat().st_mode & 0o777 == 0o700

    shown = mine.get(url)
    assert (shown.status_code, shown["Content-Type"]) == (200, "image/jpeg")
    assert shown["Cache-Control"] == "private, no-cache"
    assert shown["Cross-Origin-Resource-Policy"] == "same-origin"
    assert shown["X-Content-Type-Options"] == "nosniff"
    assert b"".join(shown.streaming_content) == saved.read_bytes()
    repeat = mine.http.get(
        f"/api/v1/{url}", headers={"If-None-Match": shown["ETag"], "Accept": "image/jpeg"}
    )
    assert repeat.status_code == 304
    assert repeat["Cache-Control"] == "private, no-cache"

    for role in (Role.MEMBER, Role.VIEWER):
        vehicle.garage.memberships.filter(user=budi).delete()
        vehicle.garage.memberships.create(user=budi, role=role)
        guest = sign_in(budi)
        assert guest.get(url).status_code == 200
        assert guest.upload(url, photo=file(picture())).status_code == 403
        assert guest.delete(url).status_code == 403
    assert stored(media) == [saved]


def test_a_thumbnail_is_a_small_copy_with_an_etag_of_its_own(
    mine: Browser, vehicle: Vehicle, media: Path
) -> None:
    url = f"{one(vehicle)}photo/"
    assert mine.get(f"{url}?size=thumbnail").status_code == 404
    mine.upload(url, photo=file(picture(size=(1200, 900))))
    full, small = mine.get(url), mine.get(f"{url}?size=thumbnail")
    assert (small.status_code, small["Content-Type"]) == (200, "image/jpeg")
    assert small["Cache-Control"] == "private, no-cache"
    with Image.open(io.BytesIO(small.content)) as image:
        assert (image.format, image.size) == ("JPEG", (640, 480))
    assert small["ETag"] != full["ETag"]
    again = mine.http.get(f"/api/v1/{url}?size=thumbnail", headers={"If-None-Match": small["ETag"]})
    assert again.status_code == 304
    assert mine.get(f"{url}?size=poster").json()["field_errors"].keys() == {"size"}
    assert len(stored(media)) == 1


@pytest.mark.django_db(transaction=True)
def test_replacing_and_removing_a_photo_leaves_no_file_behind(
    mine: Browser, vehicle: Vehicle, media: Path
) -> None:
    url = f"{one(vehicle)}photo/"
    first = mine.upload(url, photo=file(picture())).json()["photo_version"]
    second = mine.upload(url, photo=file(picture("PNG"))).json()["photo_version"]
    assert first != second
    assert [entry.stem for entry in stored(media)] == [second]
    for _ in range(2):
        removed = mine.delete(url)
        assert (removed.status_code, removed.json()["photo_version"]) == (200, None)
    assert stored(media) == []
    assert mine.get(url).status_code == 404


@pytest.mark.django_db(transaction=True)
def test_a_failed_save_keeps_the_old_photo_and_drops_the_new_file(
    mine: Browser, sari: User, vehicle: Vehicle, media: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    mine.upload(f"{one(vehicle)}photo/", photo=file(picture()))
    before, files = snapshot(vehicle), stored(media)

    def fail(*args: Any, **options: Any) -> None:
        raise IntegrityError("down")

    monkeypatch.setattr(Vehicle, "save", fail)
    with pytest.raises(IntegrityError):
        services.replace_photo(vehicle, actor=sari, upload=file(picture()))
    assert snapshot(vehicle) == before
    assert stored(media) == files


def test_location_and_other_metadata_are_removed_and_rotation_is_applied(
    mine: Browser, vehicle: Vehicle, media: Path
) -> None:
    exif = Image.Exif()
    exif[0x0112] = 6  # The phone was held upright.
    exif[0x010F] = "SecretPhoneMaker"
    exif.get_ifd(0x8825)[1] = "S"
    exif.get_ifd(0x8825)[2] = (6.0, 54.0, 0.0)
    content = picture(size=(80, 40), exif=exif, comment=b"SecretComment") + b"SecretTrailer"
    assert mine.upload(f"{one(vehicle)}photo/", photo=file(content)).status_code == 200
    [saved] = stored(media)
    assert b"Secret" not in saved.read_bytes()
    with Image.open(saved) as image:
        assert (image.format, image.size) == ("JPEG", (40, 80))
        assert not image.getexif()
        assert not {"exif", "comment", "icc_profile", "xmp"} & set(image.info)


@pytest.mark.parametrize(
    ("kind", "options"),
    [
        ("JPEG", {"mode": "CMYK"}),
        ("JPEG", {"mode": "L"}),
        ("JPEG", {"icc_profile": b"not a profile"}),
        ("PNG", {"mode": "RGBA"}),
        ("PNG", {"mode": "P"}),
        ("WEBP", {}),
    ],
)
def test_common_photo_formats_are_accepted(
    mine: Browser, vehicle: Vehicle, media: Path, kind: str, options: dict[str, Any]
) -> None:
    content = picture(kind, (2400, 1200), **options)
    assert mine.upload(f"{one(vehicle)}photo/", photo=file(content)).status_code == 200
    with Image.open(stored(media)[0]) as image:
        assert (image.format, image.mode, image.size) == ("JPEG", "RGB", (1600, 800))


@pytest.mark.parametrize(
    "content",
    [
        b"",
        b"not a photo",
        b"<svg xmlns='http://www.w3.org/2000/svg'><script/></svg>",
        picture()[:200],
        picture("GIF"),
        picture("TIFF"),
        b"\xff\xd8\xff" + b"0" * 400,
    ],
    ids=["empty", "text", "svg", "cut short", "gif", "tiff", "only a signature"],
)
def test_anything_else_is_refused(
    mine: Browser, vehicle: Vehicle, media: Path, content: bytes
) -> None:
    before = snapshot(vehicle)
    response = mine.upload(f"{one(vehicle)}photo/", photo=file(content))
    assert (response.status_code, response.json()["code"]) == (400, "invalid_photo")
    assert snapshot(vehicle) == before
    assert stored(media) == []


def test_a_missing_or_unencoded_upload_is_refused(mine: Browser, vehicle: Vehicle) -> None:
    assert mine.upload(f"{one(vehicle)}photo/").json()["code"] == "invalid_photo"
    response = mine.http.put(
        f"/api/v1/{one(vehicle)}photo/",
        data=picture(),
        content_type="image/jpeg",
        headers={"X-CSRFToken": mine.token},
    )
    assert response.status_code == 415


def test_oversized_photos_are_refused(
    mine: Browser, vehicle: Vehicle, media: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    url = f"{one(vehicle)}photo/"
    InstallationSettings.objects.create(attachment_max_mb=1)
    answers = [mine.upload(url, photo=file(b"0" * (1024 * 1024 + 1)))]
    # Far over the limit is refused by its length, before the body is read.
    with monkeypatch.context() as patch:
        patch.setattr("apps.vehicles.views.MULTIPART_OVERHEAD", 0)
        patch.setattr("apps.operations.installation.max_upload_bytes", lambda: 10)
        patch.setattr("apps.vehicles.views.PhotoUploadSerializer", None)
        answers.append(mine.upload(url, photo=file(picture())))
    monkeypatch.setattr(photos, "MAX_PIXELS", 64 * 40 - 1)
    answers.append(mine.upload(url, photo=file(picture())))
    for response in answers:
        assert (response.status_code, response.json()["code"]) == (413, "photo_too_large")
    assert stored(media) == []


def test_a_photo_lost_from_the_disk_is_not_found(
    mine: Browser, vehicle: Vehicle, media: Path
) -> None:
    # A database-only backup restores the row without its file.
    mine.upload(f"{one(vehicle)}photo/", photo=file(picture()))
    stored(media)[0].unlink()
    response = mine.get(f"{one(vehicle)}photo/")
    assert (response.status_code, response.json()["code"]) == (404, "not_found")
    assert mine.upload(f"{one(vehicle)}photo/", photo=file(picture())).status_code == 200


def test_no_public_address_serves_the_file(mine: Browser, vehicle: Vehicle, media: Path) -> None:
    mine.upload(f"{one(vehicle)}photo/", photo=file(picture()))
    name = stored(media)[0].relative_to(media).as_posix()
    for prefix in ("", "media/", "django-static/", "django-static/media/"):
        assert mine.http.get(f"/{prefix}{name}").status_code == 404


# Access


def requests(browser: Browser, garage: Garage, vehicle_id: Any) -> dict[str, Any]:
    """Every vehicle endpoint, with a body that would be valid for the owner."""
    target = f"{path(garage)}{vehicle_id}/"
    return {
        "list": browser.get(path(garage)),
        "list all": browser.get(f"{path(garage)}?include_archived=true"),
        "read": browser.get(target),
        "photo": browser.get(f"{target}photo/"),
        "thumbnail": browser.get(f"{target}photo/?size=thumbnail"),
        "create": browser.post(path(garage), AVANZA),
        "create badly": browser.post(path(garage), {}),
        "edit": browser.patch(target, {"name": "Taken"}),
        "edit badly": browser.patch(target, {"name": ""}),
        "archive": browser.post(f"{target}archive/"),
        "unarchive": browser.post(f"{target}unarchive/"),
        "upload": browser.upload(f"{target}photo/", photo=file(picture())),
        "remove photo": browser.delete(f"{target}photo/"),
        "delete": browser.delete(target),
    }


@pytest.fixture
def pictured(mine: Browser, vehicle: Vehicle) -> Vehicle:
    mine.upload(f"{one(vehicle)}photo/", photo=file(picture()))
    return vehicle


@pytest.mark.parametrize("stranger", ["budi", "admin"])
def test_strangers_and_administrators_cannot_tell_a_vehicle_exists(
    garage: Garage,
    pictured: Vehicle,
    sign_in: SignIn,
    request: pytest.FixtureRequest,
    stranger: str,
) -> None:
    user: User = request.getfixturevalue(stranger)
    browser, before = sign_in(user), snapshot(pictured)
    unknown = browser.get(f"garages/{uuid4()}/").json()
    for name, response in requests(browser, garage, pictured.pk).items():
        assert (response.status_code, response.json()) == (404, unknown), name
    assert snapshot(pictured) == before
    assert Vehicle.objects.count() == 1

    # Going through a garage of their own does not help either.
    own = ensure_personal_garage(user)
    for name, response in requests(browser, own, pictured.pk).items():
        if not name.startswith(("list", "create")):
            assert (response.status_code, response.json()) == (404, unknown), name
    assert snapshot(pictured) == before


@pytest.mark.parametrize("role", [Role.MEMBER, Role.VIEWER])
@pytest.mark.parametrize("guest", ["budi", "admin"])
def test_other_members_only_read(
    garage: Garage,
    pictured: Vehicle,
    sign_in: SignIn,
    request: pytest.FixtureRequest,
    guest: str,
    role: Role,
) -> None:
    user: User = request.getfixturevalue(guest)
    garage.memberships.create(user=user, role=role)
    before = snapshot(pictured)
    for name, response in requests(sign_in(user), garage, pictured.pk).items():
        if name in {"list", "list all", "read", "photo", "thumbnail"}:
            assert response.status_code == 200, name
        else:
            assert (response.status_code, response.json()["code"]) == (
                403,
                "permission_denied",
            ), name
    assert snapshot(pictured) == before
    assert Vehicle.objects.count() == 1


def test_anonymous_requests_are_refused(
    garage: Garage, pictured: Vehicle, browser: Browser
) -> None:
    browser.session()
    before = snapshot(pictured)
    for name, response in requests(browser, garage, pictured.pk).items():
        assert (response.status_code, response.json()["code"]) == (401, "not_authenticated"), name
    assert snapshot(pictured) == before


def test_signing_out_hides_the_photo(mine: Browser, pictured: Vehicle) -> None:
    url = f"{one(pictured)}photo/"
    assert mine.get(url).status_code == 200
    mine.post("auth/logout/")
    assert mine.get(url).status_code == 401


def test_changes_without_the_csrf_token_are_refused(
    mine: Browser, garage: Garage, pictured: Vehicle
) -> None:
    before = snapshot(pictured)
    mine.token = ""
    for name, response in requests(mine, garage, pictured.pk).items():
        if name not in {"list", "list all", "read", "photo", "thumbnail"}:
            assert (response.status_code, response.json()["code"]) == (403, "csrf_failed"), name
    assert snapshot(pictured) == before


def test_the_services_check_the_owner_themselves(vehicle: Vehicle, budi: User) -> None:
    vehicle.garage.memberships.create(user=budi, role=Role.MEMBER)
    for call in (
        lambda: services.create_vehicle(vehicle.garage, actor=budi, **AVANZA),
        lambda: services.update_vehicle(vehicle, actor=budi, name="Taken"),
        lambda: services.set_archived(vehicle, actor=budi, archived=True),
        lambda: services.replace_photo(vehicle, actor=budi, upload=file(picture())),
        lambda: services.remove_photo(vehicle, actor=budi),
        lambda: services.delete_vehicle(vehicle, actor=budi, request=HttpRequest()),
    ):
        with pytest.raises(PermissionDenied):
            call()
