import json
import logging
import threading
import time
from collections.abc import Callable
from typing import Any
from urllib.parse import parse_qs, urlsplit

import pytest
from django.contrib.sessions.models import Session
from django.db import connection

from apps.accounts import oidc
from apps.accounts.models import OidcIdentity, User
from apps.garages.models import Garage, GarageMembership

from .conftest import Browser
from .fake_provider import FakeProvider

NewBrowser = Callable[[], Browser]
pytestmark = pytest.mark.django_db


def notice(reason: str) -> str:
    return f"/sign-in?notice={reason}"


def nobody_was_created() -> bool:
    return not (User.objects.exists() or OidcIdentity.objects.exists() or Garage.objects.exists())


def garage_of(browser: Browser) -> Any:
    return browser.get("garages/").json()["personal_garage"]


# First and repeated sign-ins


def test_the_first_sign_in_creates_one_account_and_one_garage(
    browser: Browser, provider: FakeProvider
) -> None:
    assert browser.oidc(provider) == "/"
    session = browser.session()
    assert session["user"] == {
        "id": str(User.objects.get().pk),
        "username": "sari",
        "display_name": "Sari Wulandari",
        "email": "sari@example.test",
        "is_administrator": False,
    }
    assert session["session_method"] == "oidc"
    identity = OidcIdentity.objects.get()
    assert (identity.issuer, identity.subject) == (provider.issuer, "subject-sari")
    assert not identity.user.has_usable_password()
    membership = GarageMembership.objects.get()
    assert (membership.user, membership.garage) == (identity.user, Garage.objects.get())
    assert garage_of(browser)["role"] == "owner"


def test_a_repeated_sign_in_returns_to_the_same_account_and_garage(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider
) -> None:
    browser.oidc(provider)
    first = browser.session()["user"], garage_of(browser)
    browser.post("auth/logout/")
    elsewhere = new_browser()
    for again in (browser, elsewhere):
        assert again.oidc(provider) == "/"
        assert (again.session()["user"], garage_of(again)) == first
    assert (User.objects.count(), Garage.objects.count()) == (1, 1)


@pytest.mark.django_db(transaction=True)
def test_simultaneous_first_sign_ins_share_one_account(
    new_browser: NewBrowser, provider: FakeProvider
) -> None:
    browsers = [new_browser() for _ in range(6)]
    answers = [provider.approve(browser.start_oidc()) for browser in browsers]
    together = threading.Barrier(len(browsers))
    arrived: list[str] = []

    def finish(browser: Browser, answer: dict[str, str]) -> None:
        try:
            together.wait()
            arrived.append(browser.callback(answer))
        finally:
            connection.close()

    threads = [
        threading.Thread(target=finish, args=pair) for pair in zip(browsers, answers, strict=True)
    ]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()

    assert arrived == ["/"] * len(browsers)
    assert User.objects.count() == OidcIdentity.objects.count() == 1
    assert Garage.objects.count() == GarageMembership.objects.count() == 1
    account = str(User.objects.get().pk)
    assert {browser.session()["user"]["id"] for browser in browsers} == {account}


# Identity


def test_a_new_name_email_and_username_keep_the_account(
    browser: Browser, provider: FakeProvider
) -> None:
    browser.oidc(provider)
    before = browser.session()["user"], garage_of(browser)
    browser.oidc(
        provider, name="Sari Hartono", email="sari@new.example", preferred_username="sari.hartono"
    )
    after = browser.session()["user"]
    assert after == {**before[0], "display_name": "Sari Hartono", "email": "sari@new.example"}
    assert garage_of(browser) == before[1]
    # Withheld or unusable values erase nothing.
    for email in (None, "not an address"):
        browser.oidc(provider, name=None, email=email)
        assert browser.session()["user"] == after
    assert User.objects.count() == 1


def test_the_same_email_never_joins_accounts(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider, sari: User
) -> None:
    sari.email = "sari@example.test"
    sari.save()
    other = new_browser()
    browser.oidc(provider)
    other.oidc(provider, sub="another-subject")
    ids = {browser.session()["user"]["id"], other.session()["user"]["id"], str(sari.pk)}
    assert len(ids) == 3
    assert garage_of(browser)["id"] != garage_of(other)["id"]
    # They all wanted the same username, so later accounts got their own.
    names = set(User.objects.values_list("username", flat=True))
    assert len(names) == 3 and all(name.startswith("sari") for name in names)


def test_the_same_subject_at_another_issuer_is_somebody_else(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider, settings: Any
) -> None:
    browser.oidc(provider)
    first = User.objects.get()
    with FakeProvider() as second:
        settings.OIDC_ISSUER = second.issuer
        # The old provider can no longer report that a session ended.
        assert browser.session()["user"] is None
        other = new_browser()
        other.oidc(second)
        assert other.session()["user"]["id"] != str(first.pk)
    assert set(OidcIdentity.objects.values_list("subject", flat=True)) == {"subject-sari"}
    assert User.objects.count() == 2


@pytest.mark.parametrize("name", [None, "", "  ", "😀", 7])
def test_an_unusable_username_gets_a_plain_one(
    browser: Browser, provider: FakeProvider, name: Any
) -> None:
    assert browser.oidc(provider, preferred_username=name) == "/"
    assert User.objects.get().username == "user"


def test_display_values_come_from_userinfo_when_the_id_token_lacks_them(
    browser: Browser, provider: FakeProvider
) -> None:
    provider.metadata["userinfo_endpoint"] = f"{provider.issuer}/userinfo"
    provider.userinfo = {"sub": "subject-sari", "name": "From userinfo"}
    assert browser.oidc(provider, name=None) == "/"
    assert User.objects.get().display_name == "From userinfo"
    provider.userinfo = {"sub": "somebody-else", "name": "Wrong person"}
    assert browser.oidc(provider, name=None) == notice("invalid_response")


# Denial


def test_cancelling_creates_nothing_and_can_be_retried(
    browser: Browser, provider: FakeProvider
) -> None:
    url = browser.start_oidc()
    assert browser.callback(provider.refuse(url)) == notice("access_denied")
    assert nobody_was_created()
    assert browser.session()["user"] is None
    # The refused attempt is over, even if an approval for it turns up.
    assert browser.callback(provider.approve(url)) == notice("invalid_state")
    assert browser.oidc(provider) == "/"


@pytest.mark.parametrize("groups", [None, [], ["visitors"], "drivers", {"drivers": True}, [1]])
def test_the_group_rule_refuses_and_creates_nothing(
    browser: Browser, provider: FakeProvider, settings: Any, groups: Any
) -> None:
    settings.OIDC_ALLOWED_GROUP = "drivers"
    assert browser.oidc(provider, groups=groups) == notice("not_allowed")
    assert nobody_was_created()
    assert browser.session()["user"] is None


def test_the_group_rule_admits_members_and_later_refuses_former_ones(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider, settings: Any
) -> None:
    settings.OIDC_ALLOWED_GROUP = "drivers"
    assert "groups" in parse_qs(urlsplit(browser.start_oidc()).query)["scope"][0].split()
    assert browser.oidc(provider, groups=["visitors", "drivers"]) == "/"
    provider.metadata["userinfo_endpoint"] = f"{provider.issuer}/userinfo"
    provider.userinfo = {"sub": "subject-sari", "groups": ["drivers"]}
    assert new_browser().oidc(provider) == "/"
    assert new_browser().oidc(provider, groups=["visitors"]) == notice("not_allowed")
    assert User.objects.count() == 1


def test_groups_are_not_requested_without_a_rule(browser: Browser, provider: FakeProvider) -> None:
    query = parse_qs(urlsplit(browser.start_oidc()).query)
    assert query["scope"] == ["openid profile email"]


def test_a_disabled_account_is_refused_and_left_alone(
    browser: Browser, provider: FakeProvider
) -> None:
    browser.oidc(provider)
    User.objects.update(is_active=False)
    assert browser.session()["user"] is None
    assert browser.session()["session_method"] is None
    assert browser.oidc(provider, name="Changed") == notice("account_disabled")
    assert browser.session()["user"] is None
    assert User.objects.get().display_name == "Sari Wulandari"


# Forgery


def test_state_is_single_use_and_belongs_to_one_browser(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider
) -> None:
    answer = provider.approve(browser.start_oidc())
    # Somebody else's finished sign-in must not land in this browser.
    assert new_browser().callback(answer) == notice("invalid_state")
    assert browser.callback({**answer, "state": "forged"}) == notice("invalid_state")
    assert browser.callback({"code": "x", "iss": provider.issuer}) == notice("invalid_state")
    assert nobody_was_created()
    assert browser.callback(answer) == "/"
    assert browser.callback(answer) == notice("invalid_state")
    assert browser.session()["user"] is not None  # The failed repeat ended nothing.


def test_a_sign_in_begun_before_an_upgrade_has_to_start_again(
    browser: Browser, provider: FakeProvider
) -> None:
    answer = provider.approve(browser.start_oidc())
    row = Session.objects.get()
    data = row.get_decoded()
    del data[f"_state_provider_{answer['state']}"]["data"]["started_at"]
    Session.objects.update(session_data=Session.objects.encode(data))
    assert browser.callback(answer) == notice("invalid_state")


@pytest.mark.parametrize(
    "claims",
    [
        {"nonce": "forged"},
        {"nonce": None},
        {"iss": "https://elsewhere.example"},
        {"aud": "another-client"},
        {"exp": 1},
        {"exp": None},
        {"sub": None},
        {"sub": ""},
        {"sub": "x" * 256},
        {"sub": "a\x00b"},
    ],
    ids=str,
)
def test_an_id_token_with_wrong_claims_is_refused(
    browser: Browser, provider: FakeProvider, claims: dict[str, Any]
) -> None:
    assert browser.oidc(provider, **claims) == notice("invalid_response")
    assert nobody_was_created()


def test_a_forged_signature_is_refused(browser: Browser, provider: FakeProvider) -> None:
    signed = provider.sign
    stranger = provider.new_key()
    provider.sign = lambda claims, key=None: signed(claims, stranger)  # type: ignore[method-assign]
    assert browser.oidc(provider) == notice("invalid_response")
    assert nobody_was_created()


def test_an_unsigned_id_token_is_refused(browser: Browser, provider: FakeProvider) -> None:
    provider.metadata["id_token_signing_alg_values_supported"] = ["none", "RS256"]
    signed = provider.sign

    def unsigned(claims: dict[str, Any], key: Any = None) -> str:
        return "eyJhbGciOiJub25lIn0." + signed(claims).split(".")[1] + "."

    provider.sign = unsigned  # type: ignore[method-assign]
    assert browser.oidc(provider) == notice("invalid_response")
    assert nobody_was_created()


@pytest.mark.parametrize("issuer", ["https://elsewhere.example", None])
def test_an_answer_from_another_issuer_is_refused(
    browser: Browser, provider: FakeProvider, issuer: str | None
) -> None:
    answer = provider.approve(browser.start_oidc())
    del answer["iss"]
    if issuer:
        answer["iss"] = issuer
    assert browser.callback(answer) == notice("invalid_response")
    assert "/token" not in provider.requests


def test_a_replaced_signing_key_works_at_once(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider
) -> None:
    browser.oidc(provider)
    provider.key = provider.new_key()
    assert new_browser().oidc(provider) == "/"


def test_the_request_uses_pkce_and_the_configured_origin(
    browser: Browser, provider: FakeProvider
) -> None:
    browser.session()
    response = browser.post(
        "auth/oidc/login/", {}, **{"X-Forwarded-Host": "evil.example", "X-Forwarded-Proto": "https"}
    )
    query = parse_qs(urlsplit(response.json()["authorization_url"]).query)
    assert query["redirect_uri"] == ["http://localhost:8080/auth/callback"]
    assert query["code_challenge_method"] == ["S256"]
    assert query["response_type"] == ["code"]
    assert {"state", "nonce", "code_challenge"} <= query.keys()
    assert "code_verifier" not in query


# Where the browser goes afterwards


@pytest.mark.parametrize("path", ["/", "/history", "/settings/about?from=menu"])
def test_a_page_inside_the_app_is_reopened(
    browser: Browser, provider: FakeProvider, path: str
) -> None:
    assert browser.oidc(provider, return_to=path) == path


@pytest.mark.parametrize(
    "path",
    [
        "",
        "history",
        "https://evil.example/",
        "//evil.example",
        "///evil.example",
        "/\\evil.example",
        "\\\\evil.example",
        "javascript:alert(1)",
        "/\t/evil.example",
        "/history\r\nSet-Cookie: a=b",
        "/api/v1/me/",
        "/auth/provider-logout",
        "/signed-out",
        "/sign-in?notice=access_denied",
        "/" + "a" * 600,
    ],
)
def test_anywhere_else_becomes_home(browser: Browser, provider: FakeProvider, path: str) -> None:
    assert browser.oidc(provider, return_to=path) == "/"


# Outage


def test_an_outage_is_reported_before_leaving_the_app(
    browser: Browser, provider: FakeProvider
) -> None:
    browser.session()
    provider.close()
    response = browser.post("auth/oidc/login/", {})
    assert response.status_code == 503
    assert response.json()["code"] == "provider_unavailable"
    assert not Session.objects.exists()
    # Discovery is asked for every time, so recovery needs no restart either.
    provider.open()
    assert browser.oidc(provider) == "/"
    provider.close()
    assert browser.post("auth/oidc/login/", {}).status_code == 503


def test_a_provider_that_hangs_is_given_up_on(
    browser: Browser, provider: FakeProvider, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(oidc, "TIMEOUT_SECONDS", 0.2)
    browser.session()
    provider.delay = 2
    started = time.monotonic()
    assert browser.post("auth/oidc/login/", {}).status_code == 503
    assert time.monotonic() - started < 1.5


@pytest.mark.parametrize(
    "metadata",
    [{"issuer": "https://elsewhere.example"}, {"issuer": None}, {"authorization_endpoint": None}],
)
def test_a_wrong_discovery_document_stops_the_sign_in(
    browser: Browser, provider: FakeProvider, metadata: dict[str, Any]
) -> None:
    provider.metadata = metadata
    browser.session()
    response = browser.post("auth/oidc/login/", {})
    assert (response.status_code, response.json()["code"]) == (503, "provider_unavailable")


def test_an_outage_during_the_callback_returns_to_sign_in(
    browser: Browser, provider: FakeProvider
) -> None:
    answer = provider.approve(browser.start_oidc())
    provider.close()
    assert browser.callback(answer) == notice("provider_unavailable")
    provider.open()
    provider.token_answer = 502, {}
    assert browser.oidc(provider) == notice("provider_unavailable")
    provider.token_answer = 400, {"error": "invalid_client"}
    assert browser.oidc(provider) == notice("invalid_response")
    assert nobody_was_created()


def test_a_failed_attempt_leaves_an_existing_session_alone(
    browser: Browser, provider: FakeProvider
) -> None:
    browser.oidc(provider)
    url = browser.start_oidc()
    assert browser.callback(provider.refuse(url)) == notice("access_denied")
    assert browser.session()["user"]["username"] == "sari"


# Modes


def test_local_mode_has_no_provider(
    browser: Browser, provider: FakeProvider, settings: Any
) -> None:
    answer = provider.approve(browser.start_oidc())
    settings.AUTH_MODE = "local"
    session = browser.session()
    assert (session["auth_mode"], session["oidc_provider_name"]) == ("local", None)
    response = browser.post("auth/oidc/login/", {})
    assert response.status_code == 403
    assert response.json()["code"] == "oidc_sign_in_disabled"
    assert browser.callback(answer) == notice("invalid_state")
    token = {"logout_token": provider.logout_token()}
    assert browser.http.post("/auth/backchannel-logout", token).status_code == 404
    assert nobody_was_created()


def test_hybrid_mode_offers_both(
    browser: Browser, provider: FakeProvider, sari: User, settings: Any
) -> None:
    settings.OIDC_PROVIDER_NAME = "Family login"
    session = browser.session()
    assert (session["auth_mode"], session["oidc_provider_name"]) == ("hybrid", "Family login")
    signed_in = browser.login().json()
    assert (signed_in["user"]["id"], signed_in["session_method"]) == (str(sari.pk), "password")
    browser.post("auth/logout/")
    assert browser.oidc(provider) == "/"


def test_oidc_mode_offers_only_the_provider(
    browser: Browser, provider: FakeProvider, sari: User, settings: Any
) -> None:
    settings.AUTH_MODE = "oidc"
    assert browser.login().json()["code"] == "password_sign_in_disabled"
    assert browser.oidc(provider) == "/"
    assert browser.get("me/").status_code == 200


def test_switching_modes_ends_only_sessions_that_began_the_old_way(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider, sari: User, settings: Any
) -> None:
    through_provider = new_browser()
    through_provider.oidc(provider)
    settings.AUTH_MODE = "oidc"
    assert through_provider.get("me/").status_code == 200
    settings.AUTH_MODE = "hybrid"
    browser.login()
    settings.AUTH_MODE = "local"
    assert through_provider.get("me/").status_code == 401
    assert browser.get("me/").status_code == 200


# What the client may see


def test_no_token_reaches_the_client_or_the_log(
    browser: Browser, provider: FakeProvider, caplog: pytest.LogCaptureFixture
) -> None:
    caplog.set_level(logging.DEBUG, logger="apps")
    issued: list[str] = []
    exchange = provider.exchange

    def remember(form: dict[str, str]) -> Any:
        status, body = exchange(form)
        issued.extend([body["id_token"], body["access_token"]])
        return status, body

    provider.exchange = remember  # type: ignore[method-assign]
    answer = provider.approve(browser.start_oidc())
    response = browser.http.get("/auth/callback", answer)
    seen = str(response.serialize_headers()) + str(response.cookies) + caplog.text
    seen += json.dumps(browser.session())
    seen += browser.post("auth/logout/", {"include_provider": True}).content.decode()
    assert len(issued) == 2
    assert not [token for token in issued if token in seen]
    assert response.cookies["odx_session"]["httponly"]


# Signing out


def test_signing_out_here_leaves_the_provider_alone(
    browser: Browser, provider: FakeProvider
) -> None:
    browser.oidc(provider)
    response = browser.post("auth/logout/")
    assert response.json()["user"] is None
    assert response.json()["logout_url"] is None
    assert not Session.objects.exists()


def test_signing_out_of_both_ends_this_session_first(
    browser: Browser, provider: FakeProvider
) -> None:
    browser.oidc(provider)
    id_token = Session.objects.get().get_decoded()["odx.id_token"]
    body = browser.post("auth/logout/", {"include_provider": True}).json()
    assert body["user"] is None
    assert body["logout_url"] == "http://localhost:8080/auth/provider-logout"
    assert browser.get("me/").status_code == 401

    response = browser.http.get("/auth/provider-logout")
    address = urlsplit(response["Location"])
    assert f"{address.scheme}://{address.netloc}{address.path}" == f"{provider.issuer}/end-session"
    query = parse_qs(address.query)
    assert query["id_token_hint"] == [id_token]
    assert query["post_logout_redirect_uri"] == ["http://localhost:8080/signed-out"]
    # The hint works once.
    assert browser.http.get("/auth/provider-logout")["Location"] == notice("signed_out")
    assert browser.http.get("/signed-out")["Location"] == notice("signed_out")


def test_a_provider_outage_never_blocks_signing_out(
    browser: Browser, provider: FakeProvider
) -> None:
    browser.oidc(provider)
    provider.close()
    assert browser.post("auth/logout/", {"include_provider": True}).status_code == 200
    assert browser.get("me/").status_code == 401
    response = browser.http.get("/auth/provider-logout")
    assert response["Location"] == notice("provider_still_signed_in")


def test_a_password_session_has_no_provider_to_leave(
    browser: Browser, provider: FakeProvider, sari: User
) -> None:
    browser.login()
    assert browser.post("auth/logout/", {"include_provider": True}).json()["logout_url"] is None


# Back-channel logout


def ended(provider: FakeProvider, token: str) -> int:
    response = Browser().http.post("/auth/backchannel-logout", {"logout_token": token})
    assert response["Cache-Control"] == "no-store"
    return int(response.status_code)


def test_the_provider_ends_every_session_of_one_account(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider, sari: User
) -> None:
    second, other, local = new_browser(), new_browser(), new_browser()
    browser.oidc(provider, sid="first")
    second.oidc(provider, sid=None)
    other.oidc(provider, sub="another-subject")
    local.login()
    assert ended(provider, provider.logout_token()) == 200
    assert [b.get("me/").status_code for b in (browser, second)] == [401, 401]
    assert [b.get("me/").status_code for b in (other, local)] == [200, 200]
    assert ended(provider, provider.logout_token()) == 200  # Nothing left is not an error.


def test_the_provider_can_end_a_single_session(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider
) -> None:
    second = new_browser()
    browser.oidc(provider, sid="first")
    second.oidc(provider, sid="second")
    assert ended(provider, provider.logout_token(sid="first")) == 200
    assert browser.get("me/").status_code == 401
    assert second.get("me/").status_code == 200


def test_an_unusable_provider_session_id_counts_as_none(
    browser: Browser, provider: FakeProvider
) -> None:
    browser.oidc(provider, sid="s" * 256)
    assert browser.record.oidc_session_id == ""
    assert ended(provider, provider.logout_token(sid="another")) == 200
    assert browser.get("me/").status_code == 401


def test_a_late_logout_spares_a_newer_session(browser: Browser, provider: FakeProvider) -> None:
    browser.oidc(provider)
    earlier = int(time.time()) - 600
    assert ended(provider, provider.logout_token(iat=earlier)) == 200
    assert browser.get("me/").status_code == 200


@pytest.mark.parametrize(
    "claims",
    [
        {"iss": "https://elsewhere.example"},
        {"aud": "another-client"},
        {"iat": None},
        {"iat": int(time.time()) + 3600},
        {"exp": 1},
        {"jti": None},
        {"sub": None},
        {"nonce": "an-id-token-has-one"},
        {"events": None},
        {"events": {"something-else": {}}},
        {"events": "http://schemas.openid.net/event/backchannel-logout"},
    ],
    ids=str,
)
def test_an_invalid_logout_token_ends_nothing(
    browser: Browser, provider: FakeProvider, claims: dict[str, Any]
) -> None:
    browser.oidc(provider)
    assert ended(provider, provider.logout_token(**claims)) == 400
    assert browser.get("me/").status_code == 200


def test_a_forged_logout_token_ends_nothing(browser: Browser, provider: FakeProvider) -> None:
    browser.oidc(provider)
    for token in (provider.logout_token(provider.new_key()), "", "a.b", "a.b.c"):
        assert ended(provider, token) == 400
    provider.close()
    assert ended(provider, provider.logout_token()) == 503
    assert browser.get("me/").status_code == 200
