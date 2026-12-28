"""CSRF, cookies, expiry, logout, re-authentication and back-channel logout."""

import time

import pytest
from django.contrib.sessions.models import Session

DAY = 24 * 60 * 60


def test_cookies_are_host_only_secure_and_http_only(browser):
    browser.sign_in()
    for name, age in (("__Host-odx_session", 30 * DAY), ("__Host-odx_csrf", None)):
        cookie = browser.http.cookies[name]
        assert cookie["secure"] and cookie["httponly"] and cookie["path"] == "/"
        assert cookie["samesite"] == "Lax" and not cookie["domain"]
        if age:
            assert cookie["max-age"] == age


def test_api_responses_are_not_cached_and_carry_a_policy(browser):
    response = browser.get("/api/v1/auth/session")
    assert response["Cache-Control"] == "no-store"
    assert "frame-ancestors 'none'" in response["Content-Security-Policy"]


@pytest.mark.parametrize(
    "path", ["auth/login", "auth/logout", "auth/recover", "auth/sessions/revoke-others"]
)
def test_state_changes_need_a_csrf_token(browser, path):
    browser.sign_in()
    response = browser.post(f"/api/v1/{path}", X_CSRFToken="wrong")
    assert (response.status_code, response.json()) == (403, {"code": "csrf_failed"})
    assert browser.signed_in


def test_cross_origin_request_is_refused_even_with_a_token(browser):
    browser.sign_in()
    response = browser.post("/api/v1/auth/logout", Origin="https://evil.example.test")
    assert response.status_code == 403
    assert browser.signed_in


def test_callback_without_a_matching_state_is_refused(browser, new_browser, fake):
    """Login CSRF: an attacker's valid response must not sign a victim in."""
    attacker = new_browser()
    params = fake.authorize(attacker.begin())
    assert browser.finish(params) == "/?auth_error=invalid_state"
    assert not browser.signed_in


def test_callback_cannot_be_replayed(browser, fake):
    params = fake.authorize(browser.begin())
    assert browser.finish(params) == "/"
    assert browser.finish(params) == "/?auth_error=invalid_state"
    assert browser.signed_in


def test_cancelled_attempt_cannot_be_completed_later(browser, fake):
    params = fake.authorize(browser.begin())
    cancelled = {"state": params["state"], "iss": params["iss"], "error": "access_denied"}
    assert browser.finish(cancelled) == "/?auth_error=access_denied"
    assert browser.finish(params) == "/?auth_error=invalid_state"
    assert not browser.signed_in


def test_two_tabs_can_sign_in_at_the_same_time(browser, fake):
    first = fake.authorize(browser.begin(next="/one"))
    second = fake.authorize(browser.begin(next="/two"))
    assert browser.finish(second) == "/two"
    assert browser.finish(first) == "/one"


def test_session_and_csrf_keys_rotate_on_sign_in(browser):
    browser.begin()
    before = browser.http.cookies["__Host-odx_session"].value
    csrf_before = browser.http.cookies["__Host-odx_csrf"].value
    browser.sign_in()
    assert browser.http.cookies["__Host-odx_session"].value != before
    assert browser.http.cookies["__Host-odx_csrf"].value != csrf_before
    assert not Session.objects.filter(session_key=before).exists()


def test_protected_api_needs_a_session(browser):
    response = browser.get("/api/v1/garage")
    assert (response.status_code, response.json()) == (401, {"code": "not_authenticated"})


def test_idle_session_expires_and_the_same_account_returns(browser, clock):
    browser.sign_in()
    account = browser.session()["account"]["id"]
    clock.offset = 30 * DAY + 1
    assert browser.get("/api/v1/garage").status_code == 401
    clock.offset = 0
    browser.sign_in()
    assert browser.session()["account"]["id"] == account


def test_active_session_slides_until_the_absolute_limit(browser, clock):
    browser.sign_in()
    for day in range(20, 180, 20):
        clock.offset = day * DAY
        assert browser.signed_in, day
    clock.offset = 179 * DAY
    assert browser.signed_in
    clock.offset = 180 * DAY + 1
    assert not browser.signed_in
    assert not Session.objects.filter(
        session_key=browser.http.cookies["__Host-odx_session"].value or "gone"
    ).exists()


def test_shared_device_uses_a_browser_session_cookie_and_short_limits(browser, clock):
    browser.sign_in(shared_device=True)
    assert not browser.http.cookies["__Host-odx_session"]["max-age"]
    assert browser.session()["session"]["kind"] == "shared"
    clock.offset = 60 * 60 + 1
    assert not browser.signed_in


def test_logout_destroys_the_server_session(browser):
    browser.sign_in()
    stolen = browser.http.cookies["__Host-odx_session"].value
    assert browser.post("/api/v1/auth/logout").json() == {"redirect": None}
    browser.http.cookies["__Host-odx_session"] = stolen
    assert not browser.signed_in


def test_provider_logout_url_names_the_registered_return_page(browser, fake):
    browser.sign_in()
    url = browser.post("/api/v1/auth/logout", {"provider": True}).json()["redirect"]
    assert url.startswith(f"{fake.issuer}/end-session?")
    assert "id_token_hint=" in url
    assert "post_logout_redirect_uri=https%3A%2F%2Fapp.example.test%2Fsigned-out" in url


def test_logout_succeeds_during_an_outage(browser, fake):
    browser.sign_in()
    fake.down()
    response = browser.post("/api/v1/auth/logout", {"provider": True}).json()
    assert response == {"redirect": None, "provider_unavailable": True}
    assert not browser.signed_in


def test_sensitive_action_needs_recent_authentication(browser, new_browser, clock):
    other = new_browser()
    other.sign_in()
    browser.sign_in()
    clock.offset = 6 * 60
    response = browser.post("/api/v1/auth/sessions/revoke-others")
    assert (response.status_code, response.json()["code"]) == (403, "reauthentication_required")
    clock.offset = 0
    assert browser.post("/api/v1/auth/sessions/revoke-others").json() == {"revoked": 1}
    assert browser.signed_in
    assert not other.signed_in


def test_reauthentication_asks_for_a_fresh_login_and_keeps_the_session_kind(browser):
    browser.sign_in(shared_device=True)
    url = browser.begin(reauthenticate=True)
    assert "prompt=login" in url and "max_age=0" in url
    browser.finish(browser.fake.authorize(url))
    assert browser.session()["session"]["kind"] == "shared"


def test_reauthentication_refuses_a_stale_auth_time(browser, fake):
    browser.sign_in()
    fake.claims = {"auth_time": int(time.time()) - 3600}
    assert browser.sign_in(reauthenticate=True) == "/?auth_error=reauthentication_failed"
    assert browser.signed_in


def test_reauthentication_refuses_another_account(browser, fake):
    browser.sign_in()
    account = browser.session()["account"]["id"]
    fake.claims = {"sub": "bob-subject"}
    assert browser.sign_in(reauthenticate=True) == "/?auth_error=different_account"
    assert browser.session()["account"]["id"] == account


def notify(browser, token):
    return browser.http.post("/auth/backchannel-logout", {"logout_token": token}, secure=True)


def test_backchannel_logout_ends_only_the_named_provider_session(browser, new_browser, fake):
    browser.sign_in()
    fake.claims = {"sid": "provider-session-2"}
    other = new_browser()
    other.sign_in()
    assert notify(browser, fake.logout_token(sid="provider-session-1")).status_code == 200
    assert not browser.signed_in
    assert other.signed_in


def test_backchannel_logout_by_subject_ends_every_session_of_that_account(new_browser, fake):
    first, second, bob = new_browser(), new_browser(), new_browser()
    first.sign_in()
    second.sign_in()
    fake.claims = {"sub": "bob-subject"}
    bob.sign_in()
    assert notify(bob, fake.logout_token()).status_code == 200
    assert (first.signed_in, second.signed_in, bob.signed_in) == (False, False, True)


def test_late_backchannel_logout_spares_a_newer_session(browser, fake):
    browser.sign_in()
    assert notify(browser, fake.logout_token(iat=int(time.time()) - 60)).status_code == 200
    assert browser.signed_in


@pytest.mark.parametrize(
    ("typ", "overrides"),
    [
        ("JWT", {}),
        ("logout+jwt", {"nonce": "x"}),
        ("logout+jwt", {"events": None}),
        ("logout+jwt", {"events": {}}),
        ("logout+jwt", {"aud": "another-client"}),
        ("logout+jwt", {"iss": "https://evil.example.test"}),
        ("logout+jwt", {"exp": int(time.time()) - 3600}),
        ("logout+jwt", {"sub": None}),
    ],
    ids=["typ", "nonce", "no-events", "wrong-event", "audience", "issuer", "expired", "no-target"],
)
def test_invalid_logout_tokens_are_refused(browser, fake, typ, overrides):
    browser.sign_in()
    assert notify(browser, fake.logout_token(typ, **overrides)).status_code == 400
    assert notify(browser, "not-a-token").status_code == 400
    assert browser.signed_in


def test_stale_tab_cannot_rename_current_users_garage(browser):
    browser.sign_in()
    path = "/api/v1/garage"
    before = browser.get(path).json()
    response = browser.send("PATCH", path, {"name": "Other owner"}, X_Expected_Account="other")
    assert (response.status_code, response.json()) == (401, {"code": "different_account"})
    assert browser.get(path).json() == before
