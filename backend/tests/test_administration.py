"""The restricted administration at /admin/, seen by an operator, an owner and strangers."""

import io
import re
from collections.abc import Callable
from html import unescape
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, urlencode, urlsplit

import pytest
from django.conf import settings as django_settings
from django.contrib.admin.models import LogEntry
from django.contrib.contenttypes.models import ContentType
from django.test import Client
from PIL import Image

from apps.accounts import recovery
from apps.accounts.models import OidcIdentity, User
from apps.garages.models import Garage
from apps.garages.services import ensure_personal_garage, update_garage
from apps.operations import worker
from apps.operations.administration import site
from apps.operations.models import BackgroundJob, InstallationSettings
from apps.vehicles.models import Vehicle

from .conftest import PASSWORD, Browser
from .fake_provider import FakeProvider

NewBrowser = Callable[[], Browser]
pytestmark = pytest.mark.django_db

USERS = "/admin/accounts/user/"
SETTINGS = "/admin/operations/installationsettings/1/change/"
NEW_PASSWORD = "another-Passphrase-77"
CHOICES = {
    "registration": "provider",
    "offline_days": "30",
    "default_language": "device",
    "attachment_max_mb": "15",
    "ntfy_server": "",
    "backup_schedule": "off",
    "backup_keep": "7",
}


def edit(user: User) -> str:
    return f"{USERS}{user.pk}/change/"


def person(user: User, **changes: Any) -> dict[str, Any]:
    """The change form as the page would send it back."""
    fields = {
        "display_name": user.display_name,
        "email": user.email,
        "is_active": user.is_active,
        "is_superuser": user.is_superuser,
        **changes,
    }
    return {name: value for name, value in fields.items() if value is not False}


def post(browser: Browser, page: str, fields: dict[str, Any]) -> Any:
    return browser.http.post(page, fields, headers={"X-CSRFToken": browser.token})


def text(response: Any) -> str:
    return unescape(response.content.decode())


def goes_to(response: Any) -> tuple[str, dict[str, list[str]]]:
    assert response.status_code == 302, response.content
    parts = urlsplit(response["Location"])
    return parts.path, parse_qs(parts.query)


@pytest.fixture
def operator(browser: Browser, owner: User) -> Browser:
    """An administrator who signed in to the app a moment ago."""
    assert browser.login("owner").status_code == 200
    return browser


# Getting in


@pytest.mark.parametrize("mode", ["local", "hybrid", "oidc"])
@pytest.mark.parametrize("page", ["/admin/", USERS, SETTINGS, "/admin/garages/garage/"])
def test_a_visitor_is_sent_to_the_apps_own_sign_in(
    browser: Browser, owner: User, settings: Any, mode: str, page: str
) -> None:
    settings.AUTH_MODE = mode
    login = browser.http.get(page)
    assert goes_to(login) == ("/admin/login/", {"next": [page]})
    assert goes_to(browser.http.get(login["Location"])) == ("/sign-in", {"next": [page]})


@pytest.mark.parametrize("mode", ["local", "hybrid", "oidc"])
def test_no_page_here_takes_a_password_from_a_stranger(
    browser: Browser, owner: User, settings: Any, mode: str
) -> None:
    settings.AUTH_MODE = mode
    browser.session()
    credentials = {"username": "owner", "password": PASSWORD}
    for page in ("/admin/login/", "/admin/", "/admin/confirm/"):
        assert goes_to(post(browser, page, credentials))[0] in {"/sign-in", "/admin/login/"}
    assert browser.session()["user"] is None


def test_the_sign_in_page_is_never_told_to_leave_this_site(browser: Browser) -> None:
    for address in ("https://evil.example/admin/", "//evil.example", "/vehicles", "/admin\n/"):
        query = urlencode({"next": address})
        answer = browser.http.get(f"/admin/login/?{query}")
        assert goes_to(answer) == ("/sign-in", {"next": ["/admin/"]})


def test_an_address_without_its_slash_finds_the_administration(operator: Browser) -> None:
    for page in ("/admin", USERS.rstrip("/")):
        assert operator.http.get(page)["Location"] == f"{page}/"
    assert operator.http.get("/admin/nothing/").status_code == 404


@pytest.mark.parametrize("staff", [False, True])
def test_an_owner_is_refused(browser: Browser, owner: User, sari: User, staff: bool) -> None:
    sari.is_staff = staff  # Django's own flag alone opens nothing.
    sari.save()
    browser.login()
    for page in ("/admin/", USERS, edit(owner), SETTINGS, "/admin/confirm/", "/admin/nothing/"):
        refused = browser.http.get(page, follow=True)
        assert refused.status_code == 403
        assert "is not an administrator" in text(refused)
        assert "Installation settings" not in text(refused)
    saved = post(browser, SETTINGS, CHOICES | {"offline_days": "1"})
    assert goes_to(saved)[0] == "/admin/login/"
    assert not InstallationSettings.objects.exists()


def test_the_apps_session_rules_apply(operator: Browser, owner: User, settings: Any) -> None:
    assert operator.http.get("/admin/").status_code == 200
    settings.AUTH_MODE = "oidc"  # Which ends every session that began with a password.
    assert goes_to(operator.http.get("/admin/"))[0] == "/admin/login/"


def test_an_expired_administrator_is_out(browser: Browser, new_browser: NewBrowser) -> None:
    rescue = recovery.temporary_administrator("rescue", hours=1)
    token = recovery.create_link(rescue).split("token=")[1]
    browser.session()
    assert browser.post("auth/recovery/", {"token": token}).status_code == 200
    assert browser.http.get("/admin/").status_code == 200
    User.objects.filter(pk=rescue.pk).update(expires_at=rescue.created_at)
    assert goes_to(browser.http.get("/admin/"))[0] == "/admin/login/"


def test_signing_out_and_passwords_stay_with_the_app(operator: Browser, owner: User) -> None:
    assert goes_to(post(operator, "/admin/logout/", {}))[0] == "/settings"
    assert operator.session()["user"]["username"] == "owner"
    fields = {
        "old_password": PASSWORD,
        "new_password1": NEW_PASSWORD,
        "new_password2": NEW_PASSWORD,
    }
    assert post(operator, "/admin/password_change/", fields).status_code == 404
    assert post(operator, f"{USERS}{owner.pk}/password/", fields).status_code in {302, 404}
    owner.refresh_from_db()
    assert owner.check_password(PASSWORD)


# What stays private

SECRET_WORDS = {
    "garage": "Garasi-Rahasia",
    "vehicle": "Mobil-Rahasia",
    "plate": "B-1234-XYZ",
    "vin": "MHFM1BA3JCK000001",
    "note": "Klinik-Rahasia",
}


@pytest.fixture
def private(sari: User, new_browser: NewBrowser) -> Vehicle:
    """An owner with a garage, a vehicle, its photo and a reading, all made through the API."""
    mine = new_browser()
    mine.login()
    garage = ensure_personal_garage(sari)
    update_garage(garage, actor=sari, name=SECRET_WORDS["garage"])
    created = mine.post(
        f"garages/{garage.pk}/vehicles/",
        {
            "name": SECRET_WORDS["vehicle"],
            "vehicle_class": "car",
            "powertrain": "combustion",
            "license_plate": SECRET_WORDS["plate"],
            "vin": SECRET_WORDS["vin"],
            "submission_id": "3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001",
        },
    )
    assert created.status_code == 201, created.content
    vehicle = Vehicle.objects.get()
    picture = io.BytesIO()
    Image.new("RGB", (8, 8)).save(picture, "PNG")
    picture.seek(0)
    picture.name = "photo.png"
    assert mine.upload(f"garages/{garage.pk}/vehicles/{vehicle.pk}/photo/", photo=picture)
    reading = mine.post(
        f"garages/{garage.pk}/records/readings/",
        {
            "client_id": "3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002",
            "vehicle_id": str(vehicle.pk),
            "occurred_at": "2026-12-29T03:00:00Z",
            "entered_value": "18204",
            "entered_unit": "km",
            "notes": SECRET_WORDS["note"],
        },
    )
    assert reading.status_code == 201, reading.content
    vehicle.refresh_from_db()
    assert vehicle.photo
    return vehicle


def test_only_accounts_and_settings_have_pages() -> None:
    assert set(site._registry) == {User, InstallationSettings}
    # Stock pages that change a password, search related tables or open any kind of object.
    off = {"password_change", "password_change_done", "autocomplete", "view_on_site"}
    assert not off & {getattr(url, "name", None) for url in site.get_urls()}


def test_no_page_names_anything_an_owner_keeps(
    operator: Browser, sari: User, private: Vehicle
) -> None:
    post(operator, edit(sari), person(sari, display_name="Sari W."))  # Something for the log.
    pages = ["/admin/", USERS, f"{USERS}add/", edit(sari), SETTINGS, "/admin/accounts/"]
    pages += [f"{USERS}{sari.pk}/history/", "/admin/operations/", "/admin/confirm/"]
    ids = (str(private.pk), str(private.garage_id), str(private.photo))
    for page in pages:
        response = operator.http.get(page, follow=True)
        assert response.status_code == 200, page
        shown = text(response)
        assert not [word for word in (*SECRET_WORDS.values(), *ids) if word in shown], page

    def search(word: str) -> str:
        shown = text(operator.http.get(USERS, {"q": word}))
        return re.sub(r'name="csrfmiddlewaretoken" value="[^"]*"', "", shown).replace(word, "")

    nothing = search("Nonsense-No-One-Has")
    assert "0 users" in nothing
    for word in SECRET_WORDS.values():
        assert search(word) == nothing  # Apart from the word itself.
    logged = LogEntry.objects.get()
    assert (logged.object_repr, str(logged.user)) == ("sari", "owner")


def test_no_address_opens_a_private_object(operator: Browser, private: Vehicle) -> None:
    known, unknown = str(private.pk), "3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1fffff"
    pages = []
    for kind in ContentType.objects.exclude(model__in=("user", "installationsettings")):
        base = f"/admin/{kind.app_label}/{kind.model}/"
        pages += [base, f"{base}add/", *(f"{base}{pk}/change/" for pk in (known, unknown))]
        # Django's own shortcut tells an existing object from a missing one.
        pages += [f"/admin/r/{kind.pk}/{pk}/" for pk in (known, unknown)]
    pages += [
        "/admin/autocomplete/?app_label=vehicles&model_name=vehicle&field_name=garage&term=a",
        f"/media/{private.photo}",
        f"/admin/{private.photo}",
        f"/django-static/{private.photo}",
    ]
    assert len(pages) > 40
    for page in pages:
        assert operator.http.get(page).status_code == 404, page


def test_the_role_opens_nothing_through_the_api(operator: Browser, private: Vehicle) -> None:
    garage = f"garages/{private.garage_id}/"
    vehicle = f"{garage}vehicles/{private.pk}/"
    for path in (garage, f"{garage}vehicles/", vehicle, f"{vehicle}photo/", f"{garage}records/"):
        assert operator.get(path).status_code == 404, path
    assert operator.patch(garage, {"name": "Mine"}).status_code == 404
    assert operator.delete(vehicle).status_code == 404
    listed = operator.get("garages/").json()["garages"]
    assert [entry["role"] for entry in listed] == ["owner"]
    assert str(private.garage_id) not in str(listed)


def test_the_address_cannot_question_the_database(
    operator: Browser, sari: User, private: Vehicle
) -> None:
    guesses = {
        "password__startswith": sari.password[:8],
        "personal_garage": str(private.garage_id),
        "personal_garage__name": SECRET_WORDS["garage"],
        "personal_garage__name__icontains": "Rahasia",
        "personal_garage__vehicles__vin": SECRET_WORDS["vin"],
        "garage_memberships__garage": str(private.garage_id),
        "sessions__device_label__contains": "Chrome",
        "oidc_identities__subject": "subject-sari",
        "recovery_tokens__token_hash__startswith": "a",
        "email": "sari@example.test",
    }
    for lookup, right in guesses.items():
        for value in (right, "3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1fffff"):
            page = f"{USERS}?{urlencode({lookup: value})}"
            assert operator.http.get(page).status_code == 400, page
    # The filters on the page itself work.
    shown = text(operator.http.get(f"{USERS}?is_superuser__exact=1"))
    assert "1 user" in shown and "Sari Wulandari" not in shown


def test_nothing_can_be_deleted(operator: Browser, sari: User, private: Vehicle) -> None:
    for page in (f"{USERS}{sari.pk}/delete/", SETTINGS.replace("change", "delete")):
        for answer in (operator.http.get(page), post(operator, page, {"post": "yes"})):
            assert answer.status_code == 403
            assert not [word for word in SECRET_WORDS.values() if word in text(answer)]
    action = {"action": "delete_selected", "_selected_action": str(sari.pk), "post": "yes"}
    post(operator, USERS, action)
    assert User.objects.count() == 2
    assert Garage.objects.filter(pk=private.garage_id).exists()


# Recent proof


def test_forms_need_recent_proof(operator: Browser, sari: User) -> None:
    operator.age(reauthenticated_at=django_settings.REAUTH_SECONDS + 1)
    assert operator.http.get("/admin/").status_code == 200  # Looking is fine.
    assert operator.http.get(USERS).status_code == 200
    for page in (SETTINGS, edit(sari), f"{USERS}add/"):
        assert goes_to(operator.http.get(page)) == ("/admin/confirm/", {"next": [page]})
    refused = post(operator, edit(sari), person(sari, is_superuser=True))
    assert goes_to(refused)[0] == "/admin/confirm/"
    sari.refresh_from_db()
    assert not sari.is_superuser

    question = operator.http.get(refused["Location"])
    assert "Nothing was saved" in text(question)
    wrong = post(operator, refused["Location"], {"password": "wrong"})
    assert wrong.status_code == 200
    assert "do not match" in text(wrong) and "wrong" not in text(wrong).split("<form")[1]
    assert goes_to(post(operator, refused["Location"], {"password": PASSWORD}))[0] == edit(sari)
    assert operator.http.get(edit(sari)).status_code == 200
    # Already proven, so it goes straight on.
    assert goes_to(operator.http.get(refused["Location"]))[0] == edit(sari)


def test_forms_need_the_csrf_token(operator: Browser) -> None:
    assert operator.http.post(SETTINGS, CHOICES).status_code == 403
    assert operator.http.post("/admin/confirm/", {"password": PASSWORD}).status_code == 403


def test_the_provider_confirms_too(browser: Browser, provider: FakeProvider, settings: Any) -> None:
    settings.AUTH_MODE = "oidc"
    keeper = User.objects.create_superuser("keeper")
    OidcIdentity.objects.create(user=keeper, issuer=provider.issuer, subject="subject-sari")
    # The whole way in: from the administration through the provider and back.
    assert browser.oidc(provider, USERS) == USERS
    assert browser.http.get(USERS).status_code == 200

    def ask() -> str:
        browser.age(reauthenticated_at=django_settings.REAUTH_SECONDS + 1)
        question = browser.http.get(browser.http.get(SETTINGS)["Location"])
        assert 'type="password"' not in text(question)
        link = re.search(r'href="(/admin/confirm/provider/[^"]+)"', text(question))
        assert link
        return str(browser.http.get(link[1])["Location"])

    back = browser.callback(provider.approve(ask()))
    assert urlsplit(back).path == "/admin/confirm/"
    assert goes_to(browser.http.get(back))[0] == SETTINGS
    assert browser.http.get(SETTINGS).status_code == 200

    back = browser.callback(provider.approve(ask(), sub="subject-budi"))
    assert "a different account" in text(browser.http.get(back))
    assert goes_to(browser.http.get(SETTINGS))[0] == "/admin/confirm/"
    provider.close()
    assert "doesn’t answer" in text(browser.http.get(ask()))


def test_a_password_confirms_nothing_in_oidc_mode(
    browser: Browser, provider: FakeProvider, settings: Any
) -> None:
    settings.AUTH_MODE = "oidc"
    keeper = User.objects.create_superuser("keeper", PASSWORD)
    OidcIdentity.objects.create(user=keeper, issuer=provider.issuer, subject="subject-sari")
    browser.oidc(provider)
    browser.age(reauthenticated_at=django_settings.REAUTH_SECONDS + 1)
    assert post(browser, "/admin/confirm/", {"password": PASSWORD}).status_code == 200
    assert goes_to(browser.http.get(SETTINGS))[0] == "/admin/confirm/"


# Installation settings


def test_defaults_count_until_somebody_saves(browser: Browser) -> None:
    assert browser.get("installation/").json() == {
        "default_language": None,
        "offline_days": 30,
        "attachment_max_mb": 15,
    }
    assert not InstallationSettings.objects.exists()


def test_settings_are_saved_shown_and_logged(operator: Browser, new_browser: NewBrowser) -> None:
    chosen = {
        "registration": "closed",
        "offline_days": "14",
        "default_language": "id",
        "attachment_max_mb": "20",
        "ntfy_enabled": "on",
        "ntfy_server": "https://ntfy.example.com/",
        "backup_schedule": "weekly",
        "backup_keep": "4",
    }
    assert goes_to(operator.http.get("/admin/operations/installationsettings/"))[0] == SETTINGS
    assert goes_to(post(operator, SETTINGS, chosen))[0] == "/admin/"
    saved = InstallationSettings.objects.values().get()
    assert saved == {
        "id": 1,
        "registration": "closed",
        "offline_days": 14,
        "default_language": "id",
        "attachment_max_mb": 20,
        "ntfy_enabled": True,
        "ntfy_server": "https://ntfy.example.com",
        "backup_schedule": "weekly",
        "backup_keep": 4,
    }
    overview = text(operator.http.get("/admin/"))
    for shown in ("14 days", "Bahasa Indonesia", "20 MB", "ntfy.example.com", "Weekly, keeping 4"):
        assert shown in overview
    assert 'value="14"' in text(operator.http.get(SETTINGS))
    # Everybody's client follows, signed in or not.
    assert new_browser().get("installation/").json() == {
        "default_language": "id",
        "offline_days": 14,
        "attachment_max_mb": 20,
    }
    assert LogEntry.objects.get().object_repr == "Installation settings"


@pytest.mark.parametrize(
    "wrong",
    [
        {"offline_days": "0"},
        {"offline_days": "366"},
        {"attachment_max_mb": "0"},
        {"attachment_max_mb": "51"},
        {"backup_keep": "0"},
        {"registration": "open"},
        {"default_language": "fr"},
        {"ntfy_enabled": "on"},
        {"ntfy_server": "http://ntfy.example.com"},
        {"ntfy_server": "https://user:secret@ntfy.example.com"},
        {"ntfy_server": "https://ntfy.example.com/topic"},
        {"ntfy_server": "https://[ntfy"},
        {"ntfy_server": "javascript:alert(1)"},
    ],
)
def test_impossible_settings_are_refused(operator: Browser, wrong: dict[str, str]) -> None:
    refused = post(operator, SETTINGS, CHOICES | wrong)
    assert refused.status_code == 200
    assert "correct the error" in text(refused)
    assert InstallationSettings.objects.values().get() == {
        "id": 1,
        "ntfy_enabled": False,
        **{k: int(v) if v.isdecimal() else v for k, v in CHOICES.items()},
    }


def test_there_is_only_one_installation(operator: Browser) -> None:
    operator.http.get(SETTINGS)
    page = "/admin/operations/installationsettings/"
    assert post(operator, f"{page}add/", CHOICES).status_code == 403
    assert post(operator, f"{page}2/change/", CHOICES).status_code == 302
    assert InstallationSettings.objects.count() == 1


def test_secrets_are_masked_everywhere(operator: Browser, settings: Any) -> None:
    secrets = [
        django_settings.SECRET_KEY,
        str(django_settings.DATABASES["default"]["PASSWORD"]),
        django_settings.OIDC_CLIENT_SECRET,
        django_settings.NTFY_TOKEN,
    ]
    assert all(secrets)
    pages = ["/admin/", SETTINGS, USERS, f"{USERS}add/"]
    for page in pages:
        shown = text(operator.http.get(page))
        assert not [secret for secret in secrets if secret in shown]
    assert "******** (ODX_NTFY_TOKEN on the server)" in text(operator.http.get(SETTINGS))
    # Nobody can put one into the database either.
    post(operator, SETTINGS, CHOICES | {"ntfy_token": "tk_typed-into-the-form"})
    assert "tk_typed" not in str(InstallationSettings.objects.values().get())
    settings.NTFY_TOKEN = ""
    assert "Not set (ODX_NTFY_TOKEN" in text(operator.http.get(SETTINGS))


def test_the_overview_reports_health(operator: Browser) -> None:
    assert "Never seen" in text(operator.http.get("/admin/"))
    worker.beat()
    BackgroundJob.objects.create(
        name="clear_sessions",
        status="failed",
        scheduled_for="2026-12-29T03:00:00Z",
        error=f"ValueError: {SECRET_WORDS['vehicle']}",
    )
    shown = text(operator.http.get("/admin/"))
    assert "Never seen" not in shown and "Failed" in shown
    assert SECRET_WORDS["vehicle"] not in shown  # An error may quote somebody's record.


# Accounts


def test_an_administrator_adds_an_owner(operator: Browser, new_browser: NewBrowser) -> None:
    fields = {
        "username": "budi",
        "display_name": "Budi",
        "email": "",
        "password": NEW_PASSWORD,
        "password_again": NEW_PASSWORD,
    }
    assert goes_to(post(operator, f"{USERS}add/", fields))[0].startswith(USERS)
    budi = User.objects.get(username="budi")
    assert not (budi.is_staff or budi.is_superuser)
    theirs = new_browser()
    assert theirs.login("budi", NEW_PASSWORD).status_code == 200
    assert theirs.get("garages/").json()["personal_garage"]["role"] == "owner"
    assert theirs.http.get("/admin/", follow=True).status_code == 403
    assert NEW_PASSWORD not in str(list(LogEntry.objects.values()))


@pytest.mark.parametrize(
    ("wrong", "message"),
    [
        ({"username": "OWNER"}, "Another account has this username."),
        ({"password_again": "something-else"}, "The passwords differ."),
        ({"password": "short", "password_again": "short"}, "too short"),
        ({"password": "", "password_again": ""}, "needs a way to sign in"),
    ],
)
def test_a_new_account_is_checked(operator: Browser, wrong: dict[str, str], message: str) -> None:
    fields = {"username": "budi", "password": NEW_PASSWORD, "password_again": NEW_PASSWORD}
    refused = post(operator, f"{USERS}add/", fields | wrong)
    assert refused.status_code == 200
    assert message in text(refused)
    assert NEW_PASSWORD not in text(refused)
    assert User.objects.count() == 1


def test_an_administrator_adds_an_administrator(operator: Browser, new_browser: NewBrowser) -> None:
    fields = {
        "username": "budi",
        "password": NEW_PASSWORD,
        "password_again": NEW_PASSWORD,
        "is_superuser": "on",
    }
    post(operator, f"{USERS}add/", fields)
    theirs = new_browser()
    theirs.login("budi", NEW_PASSWORD)
    assert theirs.http.get("/admin/").status_code == 200


def test_an_existing_account_gets_no_new_way_in(operator: Browser, sari: User) -> None:
    before = User.objects.values().get(pk=sari.pk)
    form = text(operator.http.get(edit(sari)))
    assert 'type="password"' not in form and sari.password not in form
    forged = {
        "username": "owner2",
        "password": NEW_PASSWORD,
        "password_again": NEW_PASSWORD,
        "password1": NEW_PASSWORD,
        "oidc_subject": "subject-of-the-operator",
        "expires_at": "2027-01-01",
        "is_staff": "on",
    }
    assert post(operator, edit(sari), person(sari) | forged).status_code == 302
    assert User.objects.values().get(pk=sari.pk) == before
    assert not OidcIdentity.objects.exists()


def test_turning_an_account_off_ends_its_sessions(
    operator: Browser, sari: User, new_browser: NewBrowser
) -> None:
    theirs = new_browser()
    theirs.login()
    post(operator, edit(sari), person(sari, is_active=False))
    assert not sari.sessions.exists()
    assert theirs.get("me/").status_code == 401
    assert theirs.login().status_code == 401
    assert Garage.objects.filter(personal_owner=sari).exists()
    sari.refresh_from_db()
    post(operator, edit(sari), person(sari, is_active=True))
    assert theirs.login().status_code == 200


def test_a_demoted_administrator_loses_the_pages_at_once(
    operator: Browser, new_browser: NewBrowser
) -> None:
    budi = User.objects.create_superuser("budi", NEW_PASSWORD)
    theirs = new_browser()
    theirs.login("budi", NEW_PASSWORD)
    assert theirs.http.get("/admin/").status_code == 200
    post(operator, edit(budi), person(budi, is_superuser=False))
    budi.refresh_from_db()
    assert (budi.is_superuser, budi.is_staff) == (False, False)
    assert theirs.http.get("/admin/", follow=True).status_code == 403
    assert theirs.get("operations/config/").status_code == 403


def test_nobody_locks_the_installation(
    operator: Browser, owner: User, new_browser: NewBrowser
) -> None:
    # Not one's own account, whatever the form is made to say.
    post(operator, edit(owner), {"display_name": "Owner", "email": ""})
    owner.refresh_from_db()
    assert (owner.display_name, owner.is_active, owner.is_superuser) == ("Owner", True, True)

    # Not the last permanent administrator, by a temporary one.
    rescue = recovery.temporary_administrator("rescue", hours=1)
    theirs = new_browser()
    theirs.session()
    theirs.post("auth/recovery/", {"token": recovery.create_link(rescue).split("token=")[1]})
    for change in ({"is_active": False}, {"is_superuser": False}):
        refused = post(theirs, edit(owner), person(owner, **change))
        assert refused.status_code == 200
        assert "last permanent administrator" in text(refused)
    owner.refresh_from_db()
    assert owner.is_active and owner.is_superuser
    User.objects.create_superuser("budi", NEW_PASSWORD)
    assert post(theirs, edit(owner), person(owner, is_superuser=False)).status_code == 302
    owner.refresh_from_db()
    assert not owner.is_superuser


# Registration


def test_a_closed_installation_admits_only_known_people(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider
) -> None:
    assert browser.oidc(provider) == "/"
    InstallationSettings.objects.create(registration="closed")
    stranger = new_browser()
    accounts = User.objects.count(), Garage.objects.count()
    refused = stranger.oidc(provider, sub="subject-budi")
    assert refused == "/sign-in?notice=registration_closed"
    assert (User.objects.count(), Garage.objects.count()) == accounts
    assert new_browser().oidc(provider) == "/"  # Sari has an account already.


@pytest.mark.parametrize("mode", ["hybrid", "oidc"])
def test_an_administrator_admits_somebody_from_the_provider(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider, settings: Any, mode: str
) -> None:
    settings.AUTH_MODE = mode
    InstallationSettings.objects.create(registration="closed")
    keeper = User.objects.create_superuser("keeper")
    OidcIdentity.objects.create(user=keeper, issuer=provider.issuer, subject="subject-keeper")
    browser.oidc(provider, sub="subject-keeper")
    form = text(browser.http.get(f"{USERS}add/"))
    assert ('name="password"' in form) is (mode == "hybrid")
    fields = {"username": "budi", "oidc_subject": "subject-keeper"}
    assert "already opens another" in text(post(browser, f"{USERS}add/", fields))
    if mode == "oidc":
        only = {"username": "budi", "password": PASSWORD, "password_again": PASSWORD}
        assert "needs a way to sign in" in text(post(browser, f"{USERS}add/", only))
    fields["oidc_subject"] = "subject-budi"
    assert post(browser, f"{USERS}add/", fields).status_code == 302
    theirs = new_browser()
    assert theirs.oidc(provider, sub="subject-budi", name="Budi") == "/"
    assert theirs.session()["user"]["username"] == "budi"
    assert "Pocket ID" in text(browser.http.get(f"{USERS}?q=budi"))


# The pages themselves


def test_pages_are_never_kept_and_run_no_inline_script(operator: Browser, sari: User) -> None:
    for page in ("/admin/", USERS, edit(sari), SETTINGS, f"{USERS}add/", "/admin/jsi18n/"):
        response = operator.http.get(page)
        assert "no-store" in response["Cache-Control"], page
        assert "script-src 'self' 'wasm-unsafe-eval';" in response["Content-Security-Policy"]
        shown = text(response)
        assert not re.search(r"<script(?![^>]*\bsrc=)[^>]*>|\son\w+=\"", shown), page
        assert not re.search(r"(?:src|href)=\"(?:https?:)?//", shown), page


def test_the_pages_have_their_own_files(client: Client, tmp_path: Path) -> None:
    for name in ("admin/css/base.css", "odometrix/admin.css"):
        response = client.get(f"/django-static/{name}")
        assert response.status_code == 200
        assert response["Cache-Control"] == "no-cache"
    assert client.get("/django-static/rest_framework/css/default.css").status_code == 404
