import threading
from collections.abc import Callable
from typing import Any
from uuid import uuid4

import pytest
from django.core.management import call_command
from django.db import IntegrityError, connection, transaction

from apps.accounts.models import User
from apps.garages import services
from apps.garages.models import Garage, GarageMembership, Role

from .conftest import PASSWORD, Browser

pytestmark = pytest.mark.django_db

SignIn = Callable[[User], Browser]


@pytest.fixture
def sign_in(new_browser: Callable[[], Browser]) -> SignIn:
    def enter(user: User) -> Browser:
        browser = new_browser()
        assert browser.login(user.username).status_code == 200
        return browser

    return enter


@pytest.fixture
def garage(sari: User) -> Garage:
    return services.ensure_personal_garage(sari)


@pytest.fixture
def budi(db: None) -> User:
    return User.objects.create_user("budi", PASSWORD)


@pytest.fixture
def admin(db: None) -> User:
    return User.objects.create_superuser("operator", PASSWORD)


def path(garage: Garage) -> str:
    return f"garages/{garage.pk}/"


def test_the_first_sign_in_creates_the_garage_and_later_ones_return_to_it(
    sari: User, sign_in: SignIn
) -> None:
    assert not Garage.objects.exists()
    first = sign_in(sari).get("garages/")
    assert first.status_code == 200
    garage = Garage.objects.get()
    expected = {
        "id": str(garage.pk),
        "name": "My garage",
        "currency": "IDR",
        "currency_locked": False,
        "is_personal": True,
        "role": "owner",
    }
    assert first.json() == {"personal_garage": expected, "garages": [expected]}

    for _ in range(2):
        assert sign_in(sari).get("garages/").json() == first.json()
    assert Garage.objects.count() == GarageMembership.objects.count() == 1


def test_a_refused_sign_in_creates_nothing(browser: Browser, sari: User) -> None:
    assert browser.login(password="wrong").status_code == 401
    assert not Garage.objects.exists()


def test_a_session_older_than_garages_still_gets_one(sari: User, sign_in: SignIn) -> None:
    browser = sign_in(sari)
    Garage.objects.all().delete()
    assert browser.get("garages/").json()["personal_garage"]["role"] == "owner"
    assert Garage.objects.get().personal_owner == sari


@pytest.mark.parametrize("mode", ["local", "hybrid", "oidc"])
def test_bootstrap_gives_the_administrator_one_garage(
    monkeypatch: pytest.MonkeyPatch, sign_in: SignIn, settings: Any, mode: str
) -> None:
    settings.AUTH_MODE = mode
    if mode == "oidc":
        monkeypatch.delenv("ODX_BOOTSTRAP_PASSWORD", raising=False)
    else:
        monkeypatch.setenv("ODX_BOOTSTRAP_PASSWORD", PASSWORD)
    for _ in range(2):
        call_command("bootstrap_admin", "--username", "owner", "--if-missing")
    garage = Garage.objects.get()
    owner = User.objects.get()
    assert garage.personal_owner == owner
    assert garage.memberships.get().role == Role.OWNER
    if mode != "oidc":
        body = sign_in(owner).get("garages/").json()
        assert body["personal_garage"]["id"] == str(garage.pk)
        assert Garage.objects.count() == 1


@pytest.mark.django_db(transaction=True)
def test_simultaneous_provisioning_creates_one_garage(sari: User) -> None:
    count = 8
    barrier = threading.Barrier(count)
    results: list[Any] = []

    def run() -> None:
        try:
            user = User.objects.get(pk=sari.pk)
            barrier.wait(timeout=10)
            garage = services.ensure_personal_garage(user)
            # The owner is there as soon as anyone can see the garage.
            results.append((garage.pk, garage.memberships.get().role))
        except Exception as error:
            results.append(error)
        finally:
            connection.close()

    threads = [threading.Thread(target=run) for _ in range(count)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    assert results == [(Garage.objects.get().pk, "owner")] * count
    assert GarageMembership.objects.count() == 1


def refused(constraint: str, write: Callable[[], object]) -> None:
    with pytest.raises(IntegrityError, match=constraint), transaction.atomic():
        write()


def test_the_database_keeps_one_owner_and_one_role_per_person(garage: Garage, budi: User) -> None:
    add = garage.memberships.create
    refused("garages_one_owner_per_garage", lambda: add(user=budi, role=Role.OWNER))
    refused("garages_known_role", lambda: add(user=budi, role="admin"))
    add(user=budi, role=Role.MEMBER)
    refused("garages_one_role_per_user", lambda: add(user=budi, role=Role.VIEWER))
    refused(
        "garages_one_owner_per_garage",
        lambda: garage.memberships.filter(user=budi).update(role=Role.OWNER),
    )


def test_the_database_keeps_one_personal_garage_per_person(garage: Garage, sari: User) -> None:
    refused("personal_owner", lambda: Garage.objects.create(personal_owner=sari))
    # Household garages are not personal, so nothing limits those.
    assert Garage.objects.create().is_personal is False
    assert Garage.objects.create().is_personal is False


@pytest.mark.parametrize("code", ["", "id", "idr", "I1R"])
def test_the_database_keeps_one_well_formed_currency(garage: Garage, code: str) -> None:
    rows = Garage.objects.filter(pk=garage.pk)
    refused("garages_garage_currency_code", lambda: rows.update(currency=code))
    refused("currency", lambda: rows.update(currency=None))


def test_the_owner_changes_name_and_currency(garage: Garage, sari: User, sign_in: SignIn) -> None:
    browser = sign_in(sari)
    response = browser.patch(path(garage), {"name": "  Rumah Wulandari ", "currency": "SGD"})
    assert response.status_code == 200
    assert response.json() == browser.get(path(garage)).json()
    assert response.json()["name"] == "Rumah Wulandari"
    assert response.json()["currency"] == "SGD"

    assert browser.patch(path(garage), {"name": "Garasi"}).json()["currency"] == "SGD"
    assert browser.patch(path(garage), {"currency": "IDR"}).json()["name"] == "Garasi"


@pytest.mark.parametrize(
    "body",
    [
        {"currency": "idr"},
        {"currency": "ZZZ"},
        {"currency": "RUPIAH"},
        {"currency": None},
        {"name": " "},
        {"name": "x" * 81},
        {"name": "Garasi", "currency": "XXX"},
    ],
)
def test_unusable_settings_change_nothing(
    garage: Garage, sari: User, sign_in: SignIn, body: Any
) -> None:
    response = sign_in(sari).patch(path(garage), body)
    assert response.status_code == 400
    assert response.json()["code"] == "invalid"
    assert set(response.json()["field_errors"]) <= set(body)
    garage.refresh_from_db()
    assert (garage.name, garage.currency) == ("My garage", "IDR")


def test_only_name_and_currency_can_be_written(
    garage: Garage, sari: User, budi: User, sign_in: SignIn
) -> None:
    Garage.objects.update(currency_locked=True)
    body = {
        "id": str(uuid4()),
        "currency_locked": False,
        "is_personal": False,
        "personal_owner": str(budi.pk),
        "role": "viewer",
    }
    browser = sign_in(sari)
    before = browser.get(path(garage)).json()
    assert browser.patch(path(garage), body).json() == before
    garage.refresh_from_db()
    assert garage.personal_owner == sari


def test_a_locked_currency_stays_and_the_name_does_not(
    garage: Garage, sari: User, sign_in: SignIn
) -> None:
    Garage.objects.update(currency_locked=True)
    browser = sign_in(sari)
    response = browser.patch(path(garage), {"name": "Garasi", "currency": "USD"})
    assert response.status_code == 409
    assert response.json()["code"] == "currency_locked"
    assert browser.get(path(garage)).json()["name"] == "My garage"

    # Repeating the current code changes nothing, so a settings form may send both fields.
    response = browser.patch(path(garage), {"name": "Garasi", "currency": "IDR"})
    assert response.status_code == 200
    assert response.json()["name"] == "Garasi"
    assert response.json()["currency_locked"] is True


def test_the_lock_is_read_from_the_database_not_a_stale_copy(garage: Garage, sari: User) -> None:
    Garage.objects.update(currency_locked=True)
    assert garage.currency_locked is False
    with pytest.raises(services.CurrencyLocked):
        services.update_garage(garage, actor=sari, currency="USD")


@pytest.mark.parametrize("stranger", ["budi", "admin"])
def test_a_stranger_or_administrator_cannot_tell_the_garage_exists(
    garage: Garage, sign_in: SignIn, request: pytest.FixtureRequest, stranger: str
) -> None:
    user: User = request.getfixturevalue(stranger)
    browser = sign_in(user)
    unknown = browser.get(f"garages/{uuid4()}/")
    assert unknown.status_code == 404
    assert unknown.json()["code"] == "not_found"

    read = browser.get(path(garage))
    assert (read.status_code, read.json()) == (404, unknown.json())
    for body in ({"name": "Taken"}, {"currency": "USD"}, {"currency": "bad"}, {}):
        written = browser.patch(path(garage), body)
        assert (written.status_code, written.json()) == (404, unknown.json())
    garage.refresh_from_db()
    assert (garage.name, garage.currency) == ("My garage", "IDR")

    listed = browser.get("garages/").json()
    assert [entry["id"] for entry in listed["garages"]] == [listed["personal_garage"]["id"]]
    assert listed["personal_garage"]["id"] != str(garage.pk)


@pytest.mark.parametrize("role", [Role.MEMBER, Role.VIEWER])
@pytest.mark.parametrize("guest", ["budi", "admin"])
def test_other_members_read_but_do_not_change_settings(
    garage: Garage, sign_in: SignIn, request: pytest.FixtureRequest, guest: str, role: Role
) -> None:
    user: User = request.getfixturevalue(guest)
    garage.memberships.create(user=user, role=role)
    browser = sign_in(user)
    assert browser.get(path(garage)).json()["role"] == role
    listed = browser.get("garages/").json()
    assert {entry["id"]: entry["role"] for entry in listed["garages"]} == {
        str(garage.pk): role,
        listed["personal_garage"]["id"]: "owner",
    }
    assert listed["personal_garage"]["id"] != str(garage.pk)

    response = browser.patch(path(garage), {"name": "Taken"})
    assert response.status_code == 403
    assert response.json()["code"] == "permission_denied"
    garage.refresh_from_db()
    assert garage.name == "My garage"


def test_a_removed_member_loses_access_at_once(garage: Garage, budi: User, sign_in: SignIn) -> None:
    membership = garage.memberships.create(user=budi, role=Role.MEMBER)
    browser = sign_in(budi)
    assert browser.get(path(garage)).status_code == 200
    membership.delete()
    assert browser.get(path(garage)).status_code == 404


def test_anonymous_requests_are_refused(garage: Garage, browser: Browser) -> None:
    browser.session()
    for response in (
        browser.get("garages/"),
        browser.get(path(garage)),
        browser.patch(path(garage), {"name": "Taken"}),
    ):
        assert response.status_code == 401
        assert response.json()["code"] == "not_authenticated"


def test_a_change_without_the_csrf_token_is_refused(
    garage: Garage, sari: User, sign_in: SignIn
) -> None:
    browser = sign_in(sari)
    browser.token = ""
    response = browser.patch(path(garage), {"name": "Forged"})
    assert (response.status_code, response.json()["code"]) == (403, "csrf_failed")


def test_currency_locks_only_after_the_first_monetary_record(
    garage: Garage, sari: User, sign_in: SignIn
) -> None:
    browser = sign_in(sari)

    # Before any monetary record, owner can rename and change currency freely.
    first = browser.patch(path(garage), {"name": "Rumah Wulandari", "currency": "SGD"})
    assert first.status_code == 200
    assert (first.json()["currency"], first.json()["currency_locked"]) == ("SGD", False)

    # A vehicle purchase price and a standalone odometer reading do not lock the currency.
    vehicle = browser.post(
        f"{path(garage)}vehicles/",
        {
            "submission_id": str(uuid4()),
            "name": "Avanza",
            "vehicle_class": "car",
            "powertrain": "combustion",
            "purchase_price": "25000.000",
        },
    )
    assert vehicle.status_code == 201
    vehicle_id = vehicle.json()["id"]
    assert vehicle.json()["purchase_currency"] == "SGD"

    reading = browser.post(
        f"{path(garage)}records/readings/",
        {
            "client_id": str(uuid4()),
            "vehicle_id": vehicle_id,
            "occurred_at": "2026-12-29T07:00:00Z",
            "entered_value": "18742.0",
            "entered_unit": "km",
        },
    )
    assert reading.status_code == 201
    assert browser.get(path(garage)).json()["currency_locked"] is False

    # Changing currency again still works and preserves the vehicle's original purchase_currency.
    switched = browser.patch(path(garage), {"currency": "USD"})
    assert switched.status_code == 200
    assert (switched.json()["currency"], switched.json()["currency_locked"]) == ("USD", False)
    assert browser.get(f"{path(garage)}vehicles/{vehicle_id}/").json()["purchase_currency"] == "SGD"

    # First monetary record locks the garage currency in the same transaction.
    expense = browser.post(
        f"{path(garage)}records/expenses/",
        {
            "client_id": str(uuid4()),
            "vehicle_id": vehicle_id,
            "occurred_at": "2026-12-29T08:00:00Z",
            "total_amount": "12.500",
            "currency": "USD",
            "expense": {"category": "parking", "label": "Mall"},
        },
    )
    assert expense.status_code == 201
    after = browser.get(path(garage)).json()
    assert (after["currency"], after["currency_locked"]) == ("USD", True)

    # Further currency changes are refused with 409 currency_locked; renaming still works.
    refused = browser.patch(path(garage), {"currency": "EUR"})
    assert (refused.status_code, refused.json()["code"]) == (409, "currency_locked")
    renamed = browser.patch(path(garage), {"name": "Garasi Utama"})
    assert renamed.status_code == 200
    assert (
        renamed.json()["name"],
        renamed.json()["currency"],
        renamed.json()["currency_locked"],
    ) == (
        "Garasi Utama",
        "USD",
        True,
    )
    # Recorded amounts keep their original currency untouched.
    saved = browser.get(f"{path(garage)}records/").json()["records"]
    expenses = [r for r in saved if r["record_type"] == "expense"]
    assert len(expenses) == 1
    assert (expenses[0]["total_amount"], expenses[0]["currency"]) == ("12.500", "USD")
