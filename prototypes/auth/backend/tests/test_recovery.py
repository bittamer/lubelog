"""Operator recovery without a permanent alternative sign-in route."""

from datetime import timedelta
from io import StringIO

import pytest
from django.contrib.auth.models import User
from django.core.management import CommandError, call_command
from django.utils import timezone

from accounts.models import Identity, RecoveryGrant


def run(*args):
    out = StringIO()
    call_command("identity", *args, stdout=out)
    return out.getvalue()


def token_from(output):
    return output.strip().rsplit("#", 1)[1]


def redeem(browser, token):
    return browser.post("/api/v1/auth/recover", {"token": token})


def test_temporary_admin_can_sign_in_during_an_outage(browser, fake, clock):
    fake.down()
    output = run("recovery-link", "--temporary-admin")
    assert "https://app.example.test/recover#" in output
    assert redeem(browser, token_from(output)).status_code == 200
    assert browser.session()["session"]["kind"] == "recovery"
    user = User.objects.get()
    assert user.is_superuser and not user.has_usable_password()
    clock.offset = 60 * 60 + 1
    assert not browser.signed_in


def test_recovery_link_works_once(browser, new_browser):
    token = token_from(run("recovery-link", "--temporary-admin"))
    assert redeem(browser, token).status_code == 200
    second = new_browser()
    assert redeem(second, token).status_code == 400
    assert not second.signed_in


def test_expired_wrong_and_missing_tokens_are_refused(browser):
    token = token_from(run("recovery-link", "--temporary-admin"))
    RecoveryGrant.objects.update(expires_at=timezone.now() - timedelta(seconds=1))
    for candidate in (token, "wrong", None, ["x"]):
        assert redeem(browser, candidate).status_code == 400
    assert not browser.signed_in


def test_only_the_hash_of_a_recovery_token_is_stored(db):
    token = token_from(run("recovery-link", "--temporary-admin"))
    assert token not in RecoveryGrant.objects.get().token_hash


def test_recovery_session_exposes_no_garage(browser):
    redeem(browser, token_from(run("recovery-link", "--temporary-admin")))
    assert browser.get("/api/v1/garage").status_code == 404


def test_relink_moves_an_account_to_a_replacement_identity(browser, new_browser, fake):
    browser.sign_in()
    browser.send("PATCH", "/api/v1/garage", {"name": "Kept"})
    account = browser.session()["account"]["id"]
    old = ("--user", account, "--from-issuer", fake.issuer, "--from-subject", "alice-subject")
    assert account in run("list")
    assert "revoked 1" in run("relink", *old, "--issuer", fake.issuer, "--subject", "alice-new")
    assert not browser.signed_in
    fake.claims = {"sub": "alice-new"}
    returned = new_browser()
    returned.sign_in()
    assert returned.session()["account"]["id"] == account
    assert returned.get("/api/v1/garage").json() == {"name": "Kept"}


def test_relink_refuses_an_identity_in_use(new_browser, fake):
    first = new_browser()
    first.sign_in()
    fake.claims = {"sub": "bob-subject"}
    new_browser().sign_in()
    account = first.session()["account"]["id"]
    with pytest.raises(CommandError, match="already belongs"):
        run(
            "relink",
            "--user",
            account,
            "--from-issuer",
            fake.issuer,
            "--from-subject",
            "alice-subject",
            "--issuer",
            fake.issuer,
            "--subject",
            "bob-subject",
        )
    assert Identity.objects.count() == 2


def test_operator_can_revoke_one_account_or_all(new_browser, fake):
    alice, bob = new_browser(), new_browser()
    alice.sign_in()
    fake.claims = {"sub": "bob-subject"}
    bob.sign_in()
    assert "Revoked 1" in run("revoke-sessions", "--user", alice.session()["account"]["id"])
    assert (alice.signed_in, bob.signed_in) == (False, True)
    assert "Revoked 1" in run("revoke-sessions", "--all")
    assert not bob.signed_in


@pytest.mark.parametrize("path", ["/admin/", "/admin/login/", "/accounts/login/", "/recover"])
def test_no_password_form_is_served(client, db, path):
    response = client.get(path, secure=True)
    assert b"password" not in response.content.lower()
