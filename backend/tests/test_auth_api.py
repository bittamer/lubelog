import re
from collections.abc import Callable
from typing import Any
from uuid import uuid4

import pytest
from django.contrib.sessions.models import Session
from django.urls import URLPattern, URLResolver, get_resolver

from apps.accounts.models import User, UserSession

from .conftest import PASSWORD, Browser

DAY = 24 * 60 * 60
PUBLIC = {
    "health/",
    "installation/",
    "live/",
    "ready/",
    "auth/session/",
    "auth/login/",
    "auth/oidc/login/",
    "auth/logout/",
    "auth/recovery/",
}


def api_routes() -> set[str]:
    def walk(patterns: list[Any], prefix: str = "") -> list[str]:
        found: list[str] = []
        for entry in patterns:
            route = prefix + str(entry.pattern)
            if isinstance(entry, URLResolver):
                found += walk(entry.url_patterns, route)
            elif isinstance(entry, URLPattern) and route.startswith("api/v1/"):
                found.append(route.removeprefix("api/v1/"))
        return found

    return set(walk(get_resolver().url_patterns))


def test_the_database_is_postgresql(db: None) -> None:
    from django.db import connection

    assert connection.vendor == "postgresql"


def test_sign_in_reload_and_sign_out(browser: Browser, sari: User) -> None:
    assert browser.session()["user"] is None

    signed_in = browser.login()
    assert signed_in.status_code == 200
    assert signed_in.json()["user"] == {
        "id": str(sari.pk),
        "username": "sari",
        "display_name": "Sari Wulandari",
        "email": "",
        "is_administrator": False,
    }
    assert browser.session()["user"]["username"] == "sari"
    assert browser.get("me/").json()["display_name"] == "Sari Wulandari"

    signed_out = browser.post("auth/logout/")
    assert signed_out.status_code == 200
    assert signed_out.json()["user"] is None
    assert browser.get("me/").status_code == 401
    assert not Session.objects.exists()
    assert not UserSession.objects.exists()


def test_signing_out_twice_is_harmless(browser: Browser, sari: User) -> None:
    browser.login()
    assert browser.post("auth/logout/").status_code == 200
    assert browser.post("auth/logout/").status_code == 200


def test_a_copied_cookie_stops_working_after_sign_out(
    browser: Browser, new_browser: Callable[[], Browser], sari: User
) -> None:
    browser.login()
    thief = new_browser()
    thief.http.cookies["odx_session"] = browser.http.cookies["odx_session"].value
    assert thief.get("me/").status_code == 200
    browser.post("auth/logout/")
    assert thief.get("me/").status_code == 401


def test_sign_in_replaces_the_session_key_and_csrf_token(browser: Browser, sari: User) -> None:
    before = browser.session()["csrf_token"]
    first_key = browser.login().cookies["odx_session"].value
    assert (
        browser.post(
            "auth/login/", {"username": "sari", "password": PASSWORD}, **{"X-CSRFToken": before}
        ).json()["code"]
        == "csrf_failed"
    )
    browser.post("auth/logout/")
    assert browser.login().cookies["odx_session"].value != first_key


def test_every_endpoint_outside_the_public_list_rejects_anonymous_requests(
    browser: Browser, db: None
) -> None:
    protected = api_routes() - PUBLIC
    assert {
        "me/",
        "operations/config/",
        "auth/reauthenticate/",
        "auth/oidc/reauthenticate/",
        "auth/password/",
        "auth/sessions/",
        "auth/sessions/<uuid:session_id>/",
        "auth/sessions/revoke-others/",
    } <= protected
    for route in protected:
        response = browser.get(re.sub(r"<uuid:\w+>", str(uuid4()), route))
        assert response.status_code == 401, route
        assert response.json()["code"] == "not_authenticated"
        assert response["WWW-Authenticate"] == "Session"


def test_there_is_no_way_to_register(browser: Browser, db: None) -> None:
    # A new public endpoint has to be added here on purpose.
    assert api_routes() >= PUBLIC
    assert not [route for route in api_routes() if "regist" in route or "signup" in route]
    browser.session()
    body = {"username": "stranger", "password": PASSWORD}
    for path in ("auth/register/", "auth/signup/", "accounts/", "users/"):
        assert browser.post(path, body).status_code == 404
    assert browser.post("auth/login/", body).status_code == 401
    assert not User.objects.exists()


@pytest.mark.parametrize(
    ("username", "password"),
    [("sari", "wrong"), ("nobody", PASSWORD), ("sari", PASSWORD + " ")],
)
def test_wrong_credentials_get_one_indistinct_answer(
    browser: Browser, sari: User, username: str, password: str
) -> None:
    response = browser.login(username, password)
    assert response.status_code == 401
    assert response.json() == {
        "code": "invalid_credentials",
        "detail": "The username and password do not match.",
        "field_errors": {},
    }
    assert "odx_session" not in response.cookies


def test_a_disabled_account_cannot_sign_in_or_continue(browser: Browser, sari: User) -> None:
    browser.login()
    sari.is_active = False
    sari.save()
    assert browser.get("me/").status_code == 401
    assert browser.session()["user"] is None
    assert browser.login().json()["code"] == "invalid_credentials"


def test_username_case_is_ignored(browser: Browser, sari: User) -> None:
    assert browser.login("Sari").json()["user"]["username"] == "sari"


def test_missing_fields_are_named(browser: Browser, db: None) -> None:
    response = browser.login("", "")
    assert response.status_code == 400
    assert response.json()["code"] == "invalid"
    assert set(response.json()["field_errors"]) == {"username", "password"}


@pytest.mark.parametrize(
    "path", ["auth/login/", "auth/oidc/login/", "auth/logout/", "auth/recovery/"]
)
def test_a_write_without_the_csrf_token_is_refused(browser: Browser, sari: User, path: str) -> None:
    browser.session()
    browser.token = ""
    response = browser.post(path, {"username": "sari", "password": PASSWORD})
    assert response.status_code == 403
    assert response.json()["code"] == "csrf_failed"
    assert not Session.objects.exists()


def test_a_write_from_another_origin_is_refused(browser: Browser, sari: User) -> None:
    browser.login()
    response = browser.post("auth/logout/", Origin="https://elsewhere.example")
    assert response.json()["code"] == "csrf_failed"
    assert browser.get("me/").status_code == 200


def test_the_session_cookie_is_hidden_from_scripts(browser: Browser, sari: User) -> None:
    cookies = browser.login().cookies
    for name in ("odx_session", "odx_csrf"):
        assert cookies[name]["httponly"]
        assert cookies[name]["samesite"] == "Lax"
    assert cookies["odx_session"]["max-age"] == 30 * DAY


def test_use_extends_a_session_past_its_first_30_days(browser: Browser, sari: User) -> None:
    browser.login()
    browser.age(established_at=40 * DAY, last_seen_at=29 * DAY)
    response = browser.get("me/")
    assert response.status_code == 200
    assert response.cookies["odx_session"]["max-age"] == 30 * DAY
    assert "odx_session" not in browser.get("me/").cookies  # No write on every request.


def test_an_unused_session_ends_after_30_days(browser: Browser, sari: User) -> None:
    browser.login()
    browser.age(established_at=31 * DAY, last_seen_at=30 * DAY)
    assert browser.get("me/").status_code == 401
    assert not Session.objects.exists()
    assert not UserSession.objects.exists()


def test_the_absolute_limit_ends_a_session_in_daily_use(
    browser: Browser, sari: User, settings: Any
) -> None:
    settings.SESSION_ABSOLUTE_SECONDS = 60 * DAY
    browser.login()
    browser.age(established_at=59 * DAY, last_seen_at=DAY)
    response = browser.get("me/")
    assert response.status_code == 200
    assert response.cookies["odx_session"]["max-age"] <= DAY
    browser.age(established_at=60 * DAY, last_seen_at=60)
    assert browser.get("me/").status_code == 401


def test_hybrid_mode_accepts_passwords(browser: Browser, sari: User, settings: Any) -> None:
    settings.AUTH_MODE = "hybrid"
    assert browser.session()["auth_mode"] == "hybrid"
    assert browser.login().status_code == 200


def test_oidc_mode_refuses_passwords(browser: Browser, sari: User, settings: Any) -> None:
    settings.AUTH_MODE = "oidc"
    assert browser.session()["auth_mode"] == "oidc"
    for password in (PASSWORD, "wrong"):
        response = browser.login("sari", password)
        assert response.status_code == 403
        assert response.json()["code"] == "password_sign_in_disabled"
    assert browser.get("me/").status_code == 401


def test_switching_to_oidc_ends_password_sessions(
    browser: Browser, sari: User, settings: Any
) -> None:
    browser.login()
    settings.AUTH_MODE = "oidc"
    assert browser.get("me/").status_code == 401


def test_a_session_outside_the_index_is_not_trusted(browser: Browser, sari: User) -> None:
    browser.http.force_login(sari)
    assert browser.get("me/").status_code == 401
