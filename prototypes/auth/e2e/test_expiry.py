"""Expiry with unsaved work."""


def test_expired_session_keeps_unsaved_work_for_the_same_account(person, stack):
    alice = person()
    alice.sign_in("alice", "/settings")
    account = alice.session()["account"]["id"]
    alice.type_garage("Weekend cars")
    # A one-second idle limit puts the existing session past its expiry.
    stack.app.restart(ODX_SESSION_IDLE_SECONDS="1")
    alice.page.wait_for_timeout(1_500)
    alice.button("Save").click()
    alice.sees("Your session ended")
    alice.sees("Unsaved changes are kept on this device")
    alice.shot("11-expired")
    stack.app.restart()

    # Another account on this device sees neither the text nor the owner.
    alice.context.clear_cookies()
    alice.use_login_code("bob")
    alice.open("/settings")
    alice.begin()
    alice.finish("Bob")
    alice.sees("Unsaved changes from another account stay locked")
    alice.garage_shows("My garage")
    alice.button("Sign out", exact=True).click()

    # The same account returns to the same page and its text.
    alice.context.clear_cookies()
    alice.use_login_code("alice")
    alice.open("/settings")
    alice.begin()
    alice.finish("Alice")
    assert alice.path() == "/settings"
    assert alice.session()["account"]["id"] == account
    alice.garage_shows("Weekend cars")
    alice.button("Save").click()
    alice.sees("Saved.")
