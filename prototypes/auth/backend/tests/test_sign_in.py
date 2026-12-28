"""Round trip, denial, outage and token validation."""

import time
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import parse_qs, urlsplit

import pytest
from django.contrib.auth.models import User
from django.db import connection
from joserfc import jwt

from accounts import provider, services
from accounts.models import Garage, Identity

from .fake_provider import FakeProvider


def test_round_trip_returns_to_the_requested_page(browser):
    assert not browser.signed_in
    assert browser.sign_in(next="/settings?tab=devices") == "/settings?tab=devices"
    data = browser.session()
    assert data["account"]["display_name"] == "Alice Example"
    assert data["session"]["kind"] == "personal"
    assert browser.get("/api/v1/garage").json() == {"name": "My garage"}


def test_authorization_request_uses_pkce_nonce_state_and_the_configured_callback(browser):
    query = parse_qs(urlsplit(browser.begin()).query)
    assert query["code_challenge_method"] == ["S256"]
    assert query["nonce"] and query["state"] and query["code_challenge"]
    assert query["redirect_uri"] == ["https://app.example.test/auth/callback"]
    assert query["response_type"] == ["code"]


def test_tokens_and_subject_never_reach_the_browser(browser):
    browser.sign_in()
    text = browser.get("/api/v1/auth/session").content.decode()
    assert "alice-subject" not in text
    assert "id_token" not in text


def test_cancel_at_provider_is_reported_and_can_be_retried(browser, fake):
    params = fake.authorize(browser.begin(next="/history"))
    params = {"state": params["state"], "iss": params["iss"], "error": "access_denied"}
    assert browser.finish(params) == "/history?auth_error=access_denied"
    assert not browser.signed_in
    assert browser.sign_in() == "/"


def test_group_restriction_denies_without_creating_an_account(browser, settings):
    settings.OIDC_ALLOWED_GROUPS = frozenset({"family"})
    assert browser.sign_in() == "/?auth_error=not_allowed"
    assert not browser.signed_in
    assert not User.objects.exists()


def test_disabled_account_is_denied_and_loses_its_session(browser, new_browser):
    browser.sign_in()
    User.objects.update(is_active=False)
    assert not browser.signed_in
    assert new_browser().sign_in() == "/?auth_error=account_disabled"


def test_outage_before_sign_in_is_reported_and_recovers(browser, fake):
    fake.down()
    response = browser.post("/api/v1/auth/login")
    assert (response.status_code, response.json()) == (503, {"code": "provider_unavailable"})
    fake.up()
    assert browser.sign_in() == "/"
    assert browser.signed_in


def test_outage_is_noticed_even_when_discovery_is_cached(browser, new_browser, fake):
    browser.sign_in()
    fake.down()
    response = new_browser().post("/api/v1/auth/login")
    assert (response.status_code, response.json()) == (503, {"code": "provider_unavailable"})


def test_provider_that_accepts_but_never_answers_times_out(browser, fake):
    browser.sign_in()
    with fake.hanging():
        started = time.monotonic()
        response = browser.post("/api/v1/auth/login")
        assert response.json() == {"code": "provider_unavailable"}
        assert time.monotonic() - started < 3
    assert browser.sign_in() == "/"


def test_outage_during_callback_is_reported_and_recovers(browser, fake):
    params = fake.authorize(browser.begin())
    fake.down()
    assert browser.finish(params) == "/?auth_error=provider_unavailable"
    fake.up()
    assert browser.sign_in() == "/"


def test_existing_session_keeps_working_during_an_outage(browser, fake):
    browser.sign_in()
    fake.down()
    provider.reset_client()  # Also covers an application restart during the outage.
    assert browser.get("/api/v1/garage").status_code == 200
    renamed = browser.send("PATCH", "/api/v1/garage", {"name": "Home"})
    assert renamed.json() == {"name": "Home"}


@pytest.mark.django_db(transaction=True)
@pytest.mark.skipif(connection.vendor != "postgresql", reason="needs concurrent connections")
def test_parallel_first_sign_ins_create_one_account():
    claims = provider.Claims("https://id.example.test", "race", int(time.time()), "")

    def attempt(_: int) -> int:
        try:
            return services.resolve_user(claims).pk
        finally:
            connection.close()

    with ThreadPoolExecutor(8) as pool:
        assert len(set(pool.map(attempt, range(8)))) == 1
    assert User.objects.count() == Garage.objects.count() == Identity.objects.count() == 1


def test_email_never_links_accounts(new_browser, fake):
    new_browser().sign_in()
    fake.claims = {"sub": "mallory-subject"}
    new_browser().sign_in()
    assert Identity.objects.filter(email="alice@example.test").count() == 2
    assert User.objects.count() == Garage.objects.count() == 2


def test_same_subject_keeps_its_account_when_profile_changes(new_browser, fake):
    first = new_browser()
    first.sign_in()
    account = first.session()["account"]["id"]
    fake.claims = {"email": "new@example.test", "name": "Alice Renamed"}
    second = new_browser()
    second.sign_in()
    assert second.session()["account"] == {
        "id": account,
        "display_name": "Alice Renamed",
        "email": "new@example.test",
    }


def test_same_subject_from_another_issuer_is_another_account(browser):
    user = User.objects.create(username="other-issuer")
    Identity.objects.create(user=user, issuer="https://old.example.test", subject="alice-subject")
    browser.sign_in()
    assert browser.session()["account"]["id"] != "other-issuer"


@pytest.mark.parametrize(
    "claims",
    [
        {"iss": "https://evil.example.test"},
        {"aud": "another-client"},
        {"nonce": "replayed"},
        {"nonce": None},
        {"sub": None},
        {"exp": int(time.time()) - 3600},
        {"iat": int(time.time()) + 3600},
    ],
    ids=["issuer", "audience", "nonce", "no-nonce", "no-subject", "expired", "future"],
)
def test_invalid_id_tokens_are_refused(browser, fake, claims):
    fake.claims = claims
    assert browser.sign_in() == "/?auth_error=invalid_response"
    assert not User.objects.exists()


def test_id_token_signed_by_an_unpublished_key_is_refused(browser, fake, monkeypatch):
    attacker = FakeProvider._new_key()
    monkeypatch.setattr(
        fake,
        "sign",
        lambda claims: jwt.encode({"alg": "RS256", "kid": fake.key.kid}, claims, attacker),
    )
    assert browser.sign_in() == "/?auth_error=invalid_response"


def test_signing_key_rotation_needs_no_restart(new_browser, fake):
    new_browser().sign_in()
    fake.rotate_key()
    assert new_browser().sign_in() == "/"


def test_discovery_document_from_another_issuer_is_refused(browser, fake):
    fake.metadata = {"issuer": "https://evil.example.test"}
    response = browser.post("/api/v1/auth/login")
    assert (response.status_code, response.json()["code"]) == (503, "provider_misconfigured")


@pytest.mark.parametrize("issuer", ["https://evil.example.test", None])
def test_callback_from_another_issuer_is_refused(browser, fake, issuer):
    params = fake.authorize(browser.begin())
    del params["iss"]
    if issuer:
        params["iss"] = issuer
    assert browser.finish(params) == "/?auth_error=invalid_response"


def test_rejected_code_is_reported(browser, fake):
    fake.token_error = "invalid_grant"
    assert browser.sign_in() == "/?auth_error=invalid_response"


@pytest.mark.parametrize(
    "target",
    [
        "https://evil.example.test/",
        "//evil.example.test",
        "/\\evil.example.test",
        "javascript:alert(1)",
        "/auth/callback?code=x",
        "/api/v1/auth/session",
        "/a\r\nSet-Cookie: x=1",
        ["/"],
        None,
    ],
)
def test_unsafe_return_paths_fall_back_to_home(browser, target):
    assert browser.sign_in(next=target) == "/"
