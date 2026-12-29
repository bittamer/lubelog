"""The session index, shared devices, recent proof and the actions that need it."""

import json
import time
from collections.abc import Callable
from datetime import timedelta
from typing import Any
from urllib.parse import parse_qs, urlsplit
from uuid import uuid4

import pytest
from django.contrib.sessions.models import Session
from django.utils import timezone

from apps.accounts import devices
from apps.accounts.models import OidcIdentity, RecoveryToken, User, UserSession
from apps.operations import jobs
from apps.operations.models import InstallationSettings

from .conftest import PASSWORD, Browser
from .fake_provider import FakeProvider

NewBrowser = Callable[[], Browser]
pytestmark = pytest.mark.django_db

MINUTE, HOUR, DAY = 60, 3600, 24 * 3600
STALE = 11 * MINUTE
NEW_PASSWORD = "another-Passphrase-77"
ANDROID = (
    "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) "
    "Chrome/143.0.0.0 Mobile Safari/537.36"
)
SAFARI = (
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 "
    "(KHTML, like Gecko) Version/26.1 Mobile/15E148 Safari/604.1"
)


def listed(browser: Browser) -> Any:
    response = browser.get("auth/sessions/")
    assert response.status_code == 200
    return response.json()["sessions"]


def code(response: Any) -> tuple[int, str]:
    return response.status_code, response.json()["code"]


REFUSED = (403, "reauthentication_required")


# The index


def test_signing_in_is_listed_without_the_key(
    browser: Browser, new_browser: NewBrowser, sari: User
) -> None:
    phone = new_browser()
    phone.http.defaults["HTTP_USER_AGENT"] = SAFARI
    phone.login(shared_device=True)
    browser.http.defaults["HTTP_USER_AGENT"] = ANDROID
    browser.login()

    here, there = listed(browser)
    assert here == {
        "id": str(browser.record.pk),
        "method": "password",
        "device_label": "Chrome on Android",
        "is_shared_device": False,
        "is_current": True,
        "established_at": here["established_at"],
        "last_seen_at": here["established_at"],
        "expires_at": here["expires_at"],
    }
    assert (there["device_label"], there["is_shared_device"], there["is_current"]) == (
        "Safari on iPhone",
        True,
        False,
    )
    # The key in the cookie opens the account, so no answer may hold one.
    text = json.dumps([here, there]) + json.dumps(browser.session())
    for signed_in in (browser, phone):
        assert signed_in.http.cookies["odx_session"].value not in text


@pytest.mark.parametrize(
    ("header", "name"),
    [
        (ANDROID, "Chrome on Android"),
        (SAFARI, "Safari on iPhone"),
        (
            "Mozilla/5.0 (X11; Linux x86_64; rv:146.0) Gecko/20100101 Firefox/146.0",
            "Firefox on Linux",
        ),
        (ANDROID + " EdgA/143.0", "Edge on Android"),
        ("Mozilla/5.0 (Windows NT 10.0) Chrome/143.0 Safari/537.36 OPR/120", "Opera on Windows"),
        ("curl/8.17", ""),
        ("", ""),
        ("<script>alert(1)</script>", ""),
    ],
)
def test_a_device_gets_a_short_name(header: str, name: str) -> None:
    assert devices.label(header) == name


def test_signing_in_again_replaces_the_session(browser: Browser, sari: User) -> None:
    browser.login()
    first = browser.http.cookies["odx_session"].value
    browser.login()
    assert browser.http.cookies["odx_session"].value != first
    assert Session.objects.count() == UserSession.objects.count() == 1


def test_somebody_else_signing_in_here_leaves_nothing_behind(
    browser: Browser, sari: User, owner: User
) -> None:
    browser.login()
    browser.login("owner")
    assert UserSession.objects.get().user == owner
    assert Session.objects.count() == 1


def test_only_sessions_that_still_work_are_listed(
    browser: Browser, new_browser: NewBrowser, sari: User, settings: Any
) -> None:
    others = [new_browser() for _ in range(3)]
    for other in others:
        other.login()
    others[0].age(last_seen_at=30 * DAY)
    others[1].age(established_at=180 * DAY)
    Session.objects.filter(session_key=others[2].record.session_key).delete()
    browser.login()
    assert [entry["is_current"] for entry in listed(browser)] == [True]


def test_last_seen_moves_without_a_write_on_every_request(browser: Browser, sari: User) -> None:
    browser.login()
    browser.age(last_seen_at=4 * MINUTE)
    before = browser.record.last_seen_at
    browser.get("me/")
    assert browser.record.last_seen_at == before
    browser.age(last_seen_at=6 * MINUTE)
    browser.get("me/")
    assert timezone.now() - browser.record.last_seen_at < timedelta(minutes=1)


def test_the_daily_job_removes_what_has_ended(
    browser: Browser, new_browser: NewBrowser, sari: User
) -> None:
    expired, orphan = new_browser(), new_browser()
    for one in (browser, expired, orphan):
        one.login()
    past = timezone.now() - timedelta(minutes=1)
    UserSession.objects.filter(pk=expired.record.pk).update(expires_at=past)
    Session.objects.filter(session_key=orphan.record.session_key).delete()
    for number, expires_at in enumerate((past, timezone.now() + timedelta(minutes=5))):
        RecoveryToken.objects.create(user=sari, token_hash=str(number), expires_at=expires_at)
    for _ in range(2):  # Repeating it is harmless.
        jobs.enqueue("clear_sessions")
        job = jobs.run_next()
        assert job and job.error == ""
    assert UserSession.objects.get() == browser.record
    assert Session.objects.count() == 1
    assert RecoveryToken.objects.get().token_hash == "1"
    assert browser.get("me/").status_code == 200


# Shared devices


def test_a_shared_device_is_signed_out_after_an_hour_without_use(
    browser: Browser, sari: User
) -> None:
    signed_in = browser.login(shared_device=True)
    assert signed_in.json()["is_shared_device"] is True
    assert signed_in.cookies["odx_session"]["max-age"] == HOUR
    browser.age(established_at=2 * HOUR, last_seen_at=59 * MINUTE)
    response = browser.get("me/")
    assert response.status_code == 200
    assert response.cookies["odx_session"]["max-age"] == HOUR
    browser.age(last_seen_at=HOUR)
    assert browser.get("me/").status_code == 401
    assert not UserSession.objects.exists()


def test_a_shared_device_in_steady_use_is_signed_out_after_twelve_hours(
    browser: Browser, sari: User
) -> None:
    browser.login(shared_device=True)
    browser.age(established_at=11.5 * HOUR, last_seen_at=5 * MINUTE)
    response = browser.get("me/")
    assert response.status_code == 200
    assert response.cookies["odx_session"]["max-age"] <= HOUR / 2
    browser.age(established_at=12 * HOUR, last_seen_at=1)
    assert browser.get("me/").status_code == 401


def test_a_personal_device_keeps_the_long_limits(browser: Browser, sari: User) -> None:
    assert browser.login().json()["is_shared_device"] is False
    browser.age(established_at=13 * HOUR, last_seen_at=2 * HOUR)
    assert browser.get("me/").status_code == 200


def test_shared_limits_are_configurable(browser: Browser, sari: User, settings: Any) -> None:
    settings.SHARED_SESSION_IDLE_SECONDS = 5 * MINUTE
    browser.login(shared_device=True)
    browser.age(last_seen_at=5 * MINUTE)
    assert browser.get("me/").status_code == 401


def test_the_shared_choice_survives_the_visit_to_the_provider(
    browser: Browser, provider: FakeProvider
) -> None:
    browser.callback(provider.approve(browser.start_oidc(shared_device=True)))
    assert browser.session()["is_shared_device"] is True
    browser.post("auth/logout/")
    browser.oidc(provider)
    assert browser.session()["is_shared_device"] is False


# Opening copies without the server


def test_a_personal_device_may_open_its_copies_for_thirty_days(
    browser: Browser, sari: User
) -> None:
    assert browser.session()["offline_access_seconds"] == 0
    assert 30 * DAY - 5 <= browser.login().json()["offline_access_seconds"] <= 30 * DAY
    InstallationSettings.objects.update_or_create(
        pk=InstallationSettings.ONLY, defaults={"offline_days": 2}
    )
    assert browser.session()["offline_access_seconds"] == 2 * DAY


def test_copies_never_outlast_the_session(browser: Browser, sari: User) -> None:
    browser.login()
    browser.age(established_at=179 * DAY)
    assert DAY - 5 <= browser.session()["offline_access_seconds"] <= DAY


def test_a_shared_device_keeps_no_copies(browser: Browser, sari: User) -> None:
    assert browser.login(shared_device=True).json()["offline_access_seconds"] == 0


# Recent proof


def test_the_session_says_how_and_when_it_was_proved(
    browser: Browser, sari: User, settings: Any
) -> None:
    anonymous = browser.session()
    assert (anonymous["reauthenticated_at"], anonymous["recently_authenticated"]) == (None, False)
    assert (anonymous["can_use_password"], anonymous["can_use_provider"]) == (False, False)
    session = browser.login().json()
    assert session["recently_authenticated"] is True
    assert (session["can_use_password"], session["can_use_provider"]) == (True, False)
    browser.age(reauthenticated_at=STALE)
    assert browser.session()["recently_authenticated"] is False
    settings.REAUTH_SECONDS = 20 * MINUTE
    assert browser.session()["recently_authenticated"] is True


def test_a_password_refreshes_the_proof_and_keeps_the_session(browser: Browser, sari: User) -> None:
    browser.login()
    browser.age(reauthenticated_at=STALE, established_at=DAY)
    before = browser.record
    assert code(browser.post("auth/reauthenticate/", {"password": "wrong"})) == (
        401,
        "invalid_credentials",
    )
    assert (
        UserSession.objects.values().get()
        == UserSession.objects.filter(reauthenticated_at=before.reauthenticated_at).values().get()
    )
    assert browser.get("me/").status_code == 200

    answer = browser.post("auth/reauthenticate/", {"password": PASSWORD})
    assert answer.json()["recently_authenticated"] is True
    after = browser.record
    assert (after.pk, after.session_key) == (before.pk, before.session_key)
    # Proof does not buy a longer session.
    assert after.established_at == before.established_at


def test_oidc_mode_accepts_no_password_as_proof(
    browser: Browser, provider: FakeProvider, settings: Any
) -> None:
    settings.AUTH_MODE = "oidc"
    browser.oidc(provider)
    user = User.objects.get()
    user.set_password(PASSWORD)  # Left over from another mode.
    user.save()
    browser.oidc(provider)
    session = browser.session()
    assert (session["can_use_password"], session["can_use_provider"]) == (False, True)
    for path, body in (
        ("auth/reauthenticate/", {"password": PASSWORD}),
        ("auth/password/", {"new_password": NEW_PASSWORD}),
        ("auth/login/", {"username": "sari", "password": PASSWORD}),
    ):
        assert code(browser.post(path, body)) == (403, "password_sign_in_disabled")


def test_the_provider_refreshes_the_proof_and_keeps_the_session(
    browser: Browser, provider: FakeProvider
) -> None:
    browser.oidc(provider)
    browser.age(reauthenticated_at=STALE, established_at=DAY)
    before = browser.record
    url = browser.start_oidc("/settings/sessions?tab=1", "reauthenticate")
    query = parse_qs(urlsplit(url).query)
    assert (query["prompt"], query["max_age"]) == (["login"], ["0"])
    assert browser.callback(provider.approve(url, sid="renewed")) == (
        "/settings/sessions?tab=1&identity=confirmed"
    )
    assert browser.session()["recently_authenticated"] is True
    after = browser.record
    assert (after.pk, after.established_at) == (before.pk, before.established_at)
    # The provider will report the end of its new session, not of the one before.
    assert after.oidc_session_id == "renewed"


def test_an_ordinary_sign_in_does_not_ask_the_provider_to_ask_again(
    browser: Browser, provider: FakeProvider
) -> None:
    assert not {"prompt", "max_age"} & parse_qs(urlsplit(browser.start_oidc()).query).keys()


@pytest.mark.parametrize("auth_time", [None, int(time.time()) - HOUR])
def test_a_remembered_provider_session_is_no_recent_proof(
    browser: Browser, provider: FakeProvider, auth_time: int | None
) -> None:
    # The provider signed the person in without asking, so whoever holds the phone could do this.
    browser.oidc(provider, auth_time=auth_time)
    assert browser.session()["user"] is not None
    assert browser.session()["recently_authenticated"] is False
    assert code(browser.post("auth/sessions/revoke-others/")) == REFUSED


def test_another_provider_account_is_no_proof_and_changes_nothing(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider
) -> None:
    browser.oidc(provider)
    new_browser().oidc(provider, sub="known-subject")
    browser.age(reauthenticated_at=STALE)
    before, accounts = browser.record, User.objects.count()
    for subject in ("known-subject", "new-subject"):
        url = browser.start_oidc("/vehicles", "reauthenticate")
        answer = provider.approve(url, sub=subject)
        assert browser.callback(answer) == "/vehicles?identity=different_account"
        assert browser.callback(answer) == "/sign-in?notice=invalid_state"  # Used up.
    after = browser.record
    assert (after.user, after.session_key) == (before.user, before.session_key)
    assert after.reauthenticated_at == before.reauthenticated_at
    assert browser.session()["user"]["id"] == str(before.user.pk)
    assert User.objects.count() == accounts
    assert not OidcIdentity.objects.filter(subject="new-subject").exists()


@pytest.mark.parametrize(
    ("claims", "reason"),
    [
        ({"auth_time": None}, "not_reauthenticated"),
        ({"auth_time": int(time.time()) - HOUR}, "not_reauthenticated"),
        ({"auth_time": int(time.time()) + HOUR}, "not_reauthenticated"),
        ({"nonce": "forged"}, "invalid_response"),
    ],
    ids=str,
)
def test_a_provider_that_did_not_ask_again_is_refused(
    browser: Browser, provider: FakeProvider, claims: dict[str, Any], reason: str
) -> None:
    browser.oidc(provider)
    browser.age(reauthenticated_at=STALE)
    url = browser.start_oidc("/", "reauthenticate")
    assert browser.callback(provider.approve(url, **claims)) == f"/?identity={reason}"
    assert browser.session()["recently_authenticated"] is False


def test_cancelling_at_the_provider_changes_nothing(
    browser: Browser, provider: FakeProvider
) -> None:
    browser.oidc(provider)
    browser.age(reauthenticated_at=STALE)
    url = browser.start_oidc("/settings/sessions", "reauthenticate")
    assert browser.callback(provider.refuse(url)) == "/settings/sessions?identity=access_denied"
    session = browser.session()
    assert session["user"] is not None
    assert session["recently_authenticated"] is False


def test_proof_cannot_arrive_after_signing_out(browser: Browser, provider: FakeProvider) -> None:
    browser.oidc(provider)
    answer = provider.approve(browser.start_oidc("/", "reauthenticate"))
    browser.post("auth/logout/")
    assert browser.callback(answer) == "/sign-in?notice=invalid_state"
    assert browser.session()["user"] is None


def test_the_provider_confirms_only_accounts_it_opens(
    browser: Browser, provider: FakeProvider, sari: User, settings: Any
) -> None:
    browser.login()
    path, body = "auth/oidc/reauthenticate/", {"return_to": "/"}
    assert code(browser.post(path, body)) == (403, "provider_not_linked")
    OidcIdentity.objects.create(user=sari, issuer=provider.issuer, subject="subject-sari")
    assert browser.session()["can_use_provider"] is True
    browser.age(reauthenticated_at=STALE)
    answer = provider.approve(browser.start_oidc("/", "reauthenticate"))
    assert browser.callback(answer) == "/?identity=confirmed"
    assert browser.session()["session_method"] == "password"
    provider.close()
    assert code(browser.post(path, body)) == (503, "provider_unavailable")
    settings.AUTH_MODE = "local"
    assert code(browser.post(path, body)) == (403, "oidc_sign_in_disabled")


# Revoking


def test_revoking_needs_recent_proof(browser: Browser, new_browser: NewBrowser, sari: User) -> None:
    other, third = new_browser(), new_browser()
    for one in (browser, other, third):
        one.login()
    path = f"auth/sessions/{other.record.pk}/"
    for age in (STALE, None):
        if age:
            browser.age(reauthenticated_at=age)
        else:
            UserSession.objects.filter(pk=browser.record.pk).update(reauthenticated_at=None)
        assert code(browser.delete(path)) == REFUSED
        assert code(browser.post("auth/sessions/revoke-others/")) == REFUSED
    assert len(listed(browser)) == 3

    browser.post("auth/reauthenticate/", {"password": PASSWORD})
    assert browser.delete(path).status_code == 204
    assert other.get("me/").status_code == 401
    assert third.get("me/").status_code == 200
    assert browser.delete(path).status_code == 404
    assert browser.post("auth/sessions/revoke-others/").status_code == 204
    assert third.get("me/").status_code == 401
    assert [entry["is_current"] for entry in listed(browser)] == [True]
    assert browser.post("auth/sessions/revoke-others/").status_code == 204


def test_another_account_is_out_of_reach(
    browser: Browser, new_browser: NewBrowser, sari: User, owner: User
) -> None:
    administrator = new_browser()
    administrator.login("owner")
    browser.login()
    for mine, theirs in ((browser, administrator), (administrator, browser)):
        assert str(theirs.record.pk) not in json.dumps(listed(mine))
        assert code(mine.delete(f"auth/sessions/{theirs.record.pk}/")) == (404, "not_found")
        mine.post("auth/sessions/revoke-others/")
        assert theirs.get("me/").status_code == 200
    assert browser.delete(f"auth/sessions/{uuid4()}/").status_code == 404


def test_the_session_in_use_is_ended_by_signing_out(browser: Browser, sari: User) -> None:
    browser.login()
    assert code(browser.delete(f"auth/sessions/{browser.record.pk}/")) == (409, "current_session")
    assert browser.get("me/").status_code == 200


# Changing the password


def test_a_new_password_needs_recent_proof(browser: Browser, sari: User) -> None:
    browser.login()
    browser.age(reauthenticated_at=STALE)
    assert code(browser.post("auth/password/", {"new_password": NEW_PASSWORD})) == REFUSED
    sari.refresh_from_db()
    assert sari.check_password(PASSWORD)


@pytest.mark.parametrize("revoke_others", [True, False])
def test_a_new_password_renews_this_session(
    browser: Browser, new_browser: NewBrowser, sari: User, revoke_others: bool
) -> None:
    other = new_browser()
    other.login()
    old_token = browser.login().json()["csrf_token"]
    before = browser.record
    body = {"new_password": NEW_PASSWORD, "revoke_others": revoke_others}
    changed = browser.post("auth/password/", body)
    assert changed.status_code == 200
    after = browser.record
    assert after.pk == before.pk
    assert after.session_key != before.session_key
    assert browser.get("me/").status_code == 200
    stale = browser.post("auth/logout/", **{"X-CSRFToken": old_token})
    assert code(stale) == (403, "csrf_failed")
    assert other.get("me/").status_code == (401 if revoke_others else 200)
    assert len(listed(browser)) == (1 if revoke_others else 2)
    fresh = new_browser()
    assert fresh.login().status_code == 401
    assert fresh.login(password=NEW_PASSWORD).status_code == 200


def test_other_devices_are_signed_out_unless_asked_otherwise(
    browser: Browser, new_browser: NewBrowser, sari: User
) -> None:
    other = new_browser()
    other.login()
    browser.login()
    browser.post("auth/password/", {"new_password": NEW_PASSWORD})
    assert other.get("me/").status_code == 401


@pytest.mark.parametrize("password", ["short", "123456789012345", "1qaz2wsx3edc", "Sari Wulandari"])
def test_a_weak_password_is_refused_and_changes_nothing(
    browser: Browser, new_browser: NewBrowser, sari: User, password: str
) -> None:
    other = new_browser()
    other.login()
    browser.login()
    response = browser.post("auth/password/", {"new_password": password})
    assert code(response) == (400, "invalid")
    assert response.json()["field_errors"]["new_password"]
    sari.refresh_from_db()
    assert sari.check_password(PASSWORD)
    assert other.get("me/").status_code == 200


def test_an_account_without_a_password_gets_none(browser: Browser, provider: FakeProvider) -> None:
    browser.oidc(provider)
    assert browser.session()["can_use_password"] is False
    response = browser.post("auth/password/", {"new_password": NEW_PASSWORD})
    assert code(response) == (403, "no_password")
    assert not User.objects.get().has_usable_password()
    assert code(browser.post("auth/reauthenticate/", {"password": PASSWORD}))[0] == 401
