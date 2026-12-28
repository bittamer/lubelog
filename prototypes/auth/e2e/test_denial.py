"""Refusals by the person and by Pocket ID, forged callbacks and stable identity."""

import pytest


def test_cancel_returns_to_the_app_and_can_be_retried(person):
    alice = person()
    alice.use_login_code("alice")
    alice.open("/settings")
    alice.begin()
    alice.page.get_by_text("Don’t allow").click()
    alice.sees("Sign-in was cancelled")
    assert alice.path() == "/settings"
    assert alice.session()["account"] is None
    alice.shot("05-cancelled")
    alice.begin()
    alice.consent()
    alice.sees("Signed in as Alice Example")


def test_group_policy_denial_stays_at_pocket_id(person, stack):
    """Pocket ID v3 explains the refusal itself. The app hears of it only if the person returns."""
    stack.pocket_id.restrict_to_group(True)
    bob, alice = person(), person()
    bob.use_login_code("bob")
    bob.open()
    bob.begin()
    bob.sees("not allowed to access this service")
    bob.shot("06-denied-by-pocket-id")
    assert bob.session()["account"] is None
    bob.page.get_by_role("link", name="Cancel").click()
    bob.sees("Sign-in was cancelled")
    assert bob.session()["account"] is None
    alice.sign_in("alice")
    stack.pocket_id.restrict_to_group(False)


@pytest.mark.parametrize(
    "query", ["?code=forged&state=forged", "?error=access_denied&state=forged", ""]
)
def test_forged_callback_is_refused(person, query):
    visitor = person()
    visitor.open(f"/auth/callback{query}")
    visitor.sees("That sign-in attempt expired")
    assert visitor.session()["account"] is None


def test_email_change_at_pocket_id_keeps_the_account(person, stack):
    alice = person()
    alice.use_login_code("alice")
    alice.open()
    alice.begin()
    alice.finish("Alice")
    account = alice.session()["account"]
    profile = {
        "username": "alice",
        "email": "moved@example.test",
        "emailVerified": True,
        "firstName": "Alice",
        "lastName": "Moved",
        "displayName": "Alice Moved",
    }
    stack.pocket_id.api("PUT", f"/admin/users/{stack.pocket_id.users['alice']}", profile)
    alice.button("Sign out", exact=True).click()
    alice.begin()
    alice.sees("Signed in as Alice Moved")
    assert alice.session()["account"] == {
        "id": account["id"],
        "display_name": "Alice Moved",
        "email": "moved@example.test",
    }
