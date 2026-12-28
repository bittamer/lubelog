"""App sessions ended from the Pocket ID side through back-channel logout."""

import re


def test_pocket_id_session_revocation_ends_the_app_session(person, stack):
    alice, elsewhere = person(), person()
    alice.sign_in("alice")
    elsewhere.use_login_code("alice")
    elsewhere.open()
    elsewhere.begin()
    elsewhere.finish("Alice")
    user = stack.pocket_id.users["alice"]

    # Pocket ID announces one ended browser session by its sid.
    before = {s["id"] for s in stack.pocket_id.api("GET", f"/admin/users/{user}/sessions")}
    assert len(before) >= 2
    alice.button("Sign out of Pocket ID too").click()
    alice.page.wait_for_url(re.compile(r"/signed-out"))
    alice.page.wait_for_timeout(1_500)
    assert elsewhere.session()["account"] is not None

    # An administrator signs the person out everywhere.
    stack.pocket_id.api("DELETE", f"/admin/users/{user}/sessions")
    elsewhere.wait_until_signed_out()
    elsewhere.page.reload()
    elsewhere.sees("Your session ended")


def test_disabling_the_pocket_id_account_ends_the_app_session(person, stack):
    bob = person()
    bob.use_login_code("bob")
    bob.open()
    bob.begin()
    bob.finish("Bob")
    profile = {
        "username": "bob",
        "email": "bob@example.test",
        "emailVerified": True,
        "firstName": "Bob",
        "lastName": "Example",
        "displayName": "Bob Example",
    }
    path = f"/admin/users/{stack.pocket_id.users['bob']}"
    stack.pocket_id.api("PUT", path, {**profile, "disabled": True})
    bob.wait_until_signed_out()
    bob.open()
    bob.begin()
    bob.page.wait_for_url(re.compile("//id.localhost"))
    assert bob.session()["account"] is None
