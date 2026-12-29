"""Operator commands: identities, sessions, temporary administrators and recovery links."""

import io
import re
import threading
from collections.abc import Callable
from datetime import timedelta
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, urlsplit

import pytest
from django.contrib.sessions.models import Session
from django.core.management import CommandError, call_command
from django.db import connection
from django.utils import timezone

from apps.accounts import services
from apps.accounts.models import OidcIdentity, RecoveryToken, User, UserSession
from apps.garages.models import Garage

from .conftest import PASSWORD, Browser
from .fake_provider import FakeProvider

NewBrowser = Callable[[], Browser]
pytestmark = pytest.mark.django_db
PATH = "auth/recovery/"


def run(*args: str) -> str:
    out = io.StringIO()
    call_command(*args, stdout=out)
    return out.getvalue()


def token_in(output: str) -> str:
    match = re.search(r"http://localhost:8080(/auth/recovery\?token=\S+)", output)
    assert match, output
    return parse_qs(urlsplit(match[1]).query)["token"][0]


def redeem(browser: Browser, token: str) -> Any:
    browser.session()
    return browser.post(PATH, {"token": token})


def refused(response: Any) -> bool:
    return (response.status_code, response.json()["code"]) == (403, "recovery_link_invalid")


# Recovery links


@pytest.mark.parametrize("mode", ["local", "hybrid", "oidc"])
def test_a_link_opens_an_administrator_once_in_every_mode(
    browser: Browser, new_browser: NewBrowser, owner: User, settings: Any, mode: str
) -> None:
    settings.AUTH_MODE = mode
    token = token_in(run("recover_admin", "--username", "OWNER"))
    session = redeem(browser, token).json()
    assert session["user"]["username"] == "owner"
    assert session["session_method"] == "recovery"
    assert session["recently_authenticated"] is True
    assert browser.get("garages/").json()["personal_garage"]["role"] == "owner"
    assert browser.get("operations/config/").status_code == 200
    assert refused(redeem(new_browser(), token))
    assert refused(redeem(browser, token))
    assert browser.get("me/").status_code == 200  # The refusal ended nothing.


def test_only_a_hash_is_stored(owner: User, caplog: pytest.LogCaptureFixture) -> None:
    caplog.set_level("DEBUG")
    token = token_in(run("recover_admin", "--username", "owner"))
    assert len(token) >= 43
    stored = str(RecoveryToken.objects.values().get())
    assert token not in stored
    assert token not in caplog.text


def test_opening_the_link_does_not_use_it_up(
    browser: Browser, owner: User, settings: Any, tmp_path: Path
) -> None:
    settings.WEB_ROOT = tmp_path
    (tmp_path / "index.html").write_text("the app")
    token = token_in(run("recover_admin", "--username", "owner"))
    for method in (browser.http.get, browser.http.head):  # As link previews and scanners do.
        assert method(f"/auth/recovery?token={token}").status_code == 200
    assert browser.get(f"{PATH}?token={token}").status_code == 405
    assert browser.http.post(f"/auth/recovery?token={token}").status_code in {403, 405}
    assert not UserSession.objects.exists()
    assert redeem(browser, token).status_code == 200


def test_expired_replaced_and_invented_links_get_one_answer(browser: Browser, owner: User) -> None:
    replaced = token_in(run("recover_admin", "--username", "owner"))
    expired = token_in(run("recover_admin", "--username", "owner"))
    link = RecoveryToken.objects.get()
    left = link.expires_at - timezone.now()
    assert timedelta(minutes=14) < left <= timedelta(minutes=15)
    link.expires_at = timezone.now()
    link.save()
    answers = [redeem(browser, token) for token in (replaced, expired, "invented", link.token_hash)]
    assert all(refused(answer) for answer in answers)
    assert len({answer.content for answer in answers}) == 1
    assert browser.session()["user"] is None


def test_a_link_stops_working_with_the_account(browser: Browser, owner: User) -> None:
    for change in ({"is_active": False}, {"is_superuser": False}):
        token = token_in(run("recover_admin", "--username", "owner"))
        User.objects.filter(pk=owner.pk).update(**change)
        assert refused(redeem(browser, token))
        User.objects.filter(pk=owner.pk).update(is_active=True, is_superuser=True)


def test_links_are_for_administrators(sari: User, owner: User) -> None:
    owner.is_active = False
    owner.save()
    for name, reason in (("sari", "not an admin"), ("nobody", "No account"), ("owner", "off")):
        with pytest.raises(CommandError, match=f"{reason}.*Nothing was changed"):
            run("recover_admin", "--username", name)
    assert not RecoveryToken.objects.exists()


def test_a_recovery_session_is_short(browser: Browser, owner: User) -> None:
    answer = redeem(browser, token_in(run("recover_admin", "--username", "owner")))
    assert answer.json()["offline_access_seconds"] == 0
    assert answer.cookies["odx_session"]["max-age"] == 3600
    browser.age(established_at=12 * 3600)
    assert browser.get("me/").status_code == 401


def test_a_forgotten_password_can_be_replaced(browser: Browser, owner: User) -> None:
    redeem(browser, token_in(run("recover_admin", "--username", "owner")))
    body = {"new_password": "another-Passphrase-77"}
    assert browser.post("auth/password/", body).status_code == 200
    browser.post("auth/logout/")
    assert browser.login("owner", "another-Passphrase-77").status_code == 200


@pytest.mark.django_db(transaction=True)
def test_simultaneous_use_opens_one_session(new_browser: NewBrowser, owner: User) -> None:
    token = token_in(run("recover_admin", "--username", "owner"))
    browsers = [new_browser() for _ in range(4)]
    for browser in browsers:
        browser.session()
    together, answers = threading.Barrier(len(browsers)), []

    def use(browser: Browser) -> None:
        try:
            together.wait()
            answers.append(browser.post(PATH, {"token": token}).status_code)
        finally:
            connection.close()

    threads = [threading.Thread(target=use, args=(browser,)) for browser in browsers]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    assert sorted(answers) == [200, 403, 403, 403]
    assert UserSession.objects.count() == 1


# Temporary administrators


def test_a_temporary_administrator_ends_by_itself(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider, settings: Any
) -> None:
    settings.AUTH_MODE = "oidc"
    provider.close()  # The outage that calls for this.
    out = run("recover_admin", "--temporary", "rescue", "--hours", "2")
    assert "administrator until" in out
    rescue = User.objects.get()
    assert rescue.is_administrator and not rescue.has_usable_password()
    assert rescue.expires_at
    assert timedelta(hours=1.9) < rescue.expires_at - timezone.now() <= timedelta(hours=2)
    assert redeem(browser, token_in(out)).json()["user"]["is_administrator"] is True
    assert browser.get("operations/config/").status_code == 200

    # A session never outlives the account, and a link cannot bring it back.
    browser.age(last_seen_at=600)
    User.objects.update(expires_at=timezone.now() + timedelta(minutes=5))
    assert browser.get("me/").cookies["odx_session"]["max-age"] <= 300
    token = token_in(run("recover_admin", "--username", "rescue"))
    User.objects.update(expires_at=timezone.now())
    assert browser.get("me/").status_code == 401
    assert refused(redeem(new_browser(), token))
    with pytest.raises(CommandError, match="expired"):
        run("recover_admin", "--username", "rescue")
    assert "cannot sign in" in run("identity", "list")


def test_an_expired_account_opens_no_other_way(
    browser: Browser, provider: FakeProvider, sari: User
) -> None:
    OidcIdentity.objects.create(user=sari, issuer=provider.issuer, subject="subject-sari")
    User.objects.update(expires_at=timezone.now())
    assert browser.login().status_code == 401
    assert browser.oidc(provider) == "/sign-in?notice=account_disabled"


def test_a_temporary_administrator_can_be_renewed_but_no_account_becomes_one(
    sari: User, owner: User
) -> None:
    run("recover_admin", "--temporary", "rescue")
    User.objects.filter(username="rescue").update(expires_at=timezone.now())
    run("recover_admin", "--temporary", "Rescue")
    assert User.objects.get(username="rescue").can_sign_in
    assert Garage.objects.count() == 1
    before = list(User.objects.order_by("pk").values())
    for name in ("sari", "owner", "not a name"):
        with pytest.raises(CommandError, match="Nothing was changed"):
            run("recover_admin", "--temporary", name)
    assert list(User.objects.order_by("pk").values()) == before


def test_a_temporary_administrator_does_not_replace_the_first_one() -> None:
    run("recover_admin", "--temporary", "rescue")
    services.bootstrap_administrator(username="owner", password=PASSWORD)
    with pytest.raises(services.AdministratorExists):
        services.bootstrap_administrator(username="another", password=PASSWORD)


@pytest.mark.parametrize(
    "args",
    [
        ("--temporary", "rescue", "--hours", "0"),
        ("--temporary", "rescue", "--hours", "73"),
        ("--username", "owner", "--hours", "2"),
        ("--username", "owner", "--temporary", "rescue"),
        (),
    ],
)
def test_unclear_requests_are_refused(owner: User, args: tuple[str, ...]) -> None:
    with pytest.raises(CommandError):
        run("recover_admin", *args)
    assert User.objects.count() == 1
    assert not RecoveryToken.objects.exists()


# Identities


def test_the_list_names_accounts_and_identities(
    browser: Browser, provider: FakeProvider, owner: User
) -> None:
    browser.oidc(provider)
    out = run("identity", "list")
    assert "owner  (administrator, password)" in out
    assert "sari  (ordinary, no password)" in out
    assert f"issuer {provider.issuer}  subject subject-sari" in out
    assert owner.password not in out


def test_a_broken_link_is_repaired(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider
) -> None:
    browser.oidc(provider)
    original = browser.session()["user"]["id"]
    # The provider was set up again, so the same person has a new subject and a second account.
    stray = new_browser()
    stray.oidc(provider, sub="new-subject")
    assert stray.session()["user"]["id"] != original
    duplicate = stray.session()["user"]["username"]

    link = ("identity", "link", "--username", "sari", "--subject", "new-subject")
    with pytest.raises(CommandError, match=r"--move.*Nothing was changed"):
        run(*link)
    assert stray.get("me/").status_code == 200
    out = run(*link, "--move")
    assert f"Nothing opens “{duplicate}”" in out
    # The session belonged to an account this identity no longer opens.
    assert stray.get("me/").status_code == 401
    stray.oidc(provider, sub="new-subject")
    assert stray.session()["user"]["id"] == original
    assert User.objects.count() == 2
    with pytest.raises(CommandError, match="already opens"):
        run(*link)


def test_an_existing_account_is_linked_and_unlinked(
    browser: Browser, new_browser: NewBrowser, provider: FakeProvider, sari: User
) -> None:
    subject = ("--username", "sari", "--subject", "subject-sari")
    run("identity", "link", *subject)
    browser.oidc(provider)
    assert browser.session()["user"]["id"] == str(sari.pk)
    local = new_browser()
    local.login()

    out = run("identity", "unlink", *subject)
    assert "Nothing opens" not in out  # The password still does.
    assert browser.get("me/").status_code == 401
    assert local.get("me/").status_code == 200
    with pytest.raises(CommandError, match=r"does not open.*Nothing was changed"):
        run("identity", "unlink", *subject)
    # An equal email or username never brings the link back.
    browser.oidc(provider)
    assert browser.session()["user"]["id"] != str(sari.pk)


def test_local_mode_needs_the_issuer_named(sari: User) -> None:
    subject = ("--username", "sari", "--subject", "abc")
    with pytest.raises(CommandError, match="--issuer"):
        run("identity", "link", *subject)
    run("identity", "link", *subject, "--issuer", "https://id.example.com/")
    assert OidcIdentity.objects.get().issuer == "https://id.example.com"


# Sessions


def test_an_operator_ends_the_sessions_of_one_account(
    browser: Browser, new_browser: NewBrowser, sari: User, owner: User
) -> None:
    second, administrator = new_browser(), new_browser()
    browser.login()
    second.login()
    administrator.login("owner")
    token = token_in(run("recover_admin", "--username", "owner"))
    assert "Ended 2 session(s) of “sari”" in run("revoke_sessions", "--username", "sari")
    assert [b.get("me/").status_code for b in (browser, second)] == [401, 401]
    assert administrator.get("me/").status_code == 200
    assert "Ended 1 session(s) of “owner”" in run("revoke_sessions", "--username", "owner")
    assert refused(redeem(new_browser(), token))
    assert browser.login().status_code == 200


def test_an_operator_ends_every_session(
    browser: Browser, new_browser: NewBrowser, sari: User, owner: User
) -> None:
    administrator = new_browser()
    browser.login()
    administrator.login("owner")
    assert "Ended 2 session(s) of every account" in run("revoke_sessions", "--all")
    assert [b.get("me/").status_code for b in (browser, administrator)] == [401, 401]
    assert not Session.objects.exists()
    for args in ((), ("--username", "nobody"), ("--all", "--username", "sari")):
        with pytest.raises(CommandError):
            run("revoke_sessions", *args)
