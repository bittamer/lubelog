"""Provider outage, operator recovery and signing key rotation. Order matters in this file."""

from playwright.sync_api import expect


def test_outage_recovery_and_key_rotation(person, stack):
    alice = person()
    alice.sign_in("alice")

    # Interrupt Pocket ID after the person has left the app but before the code exchange.
    halfway = person()
    halfway.use_login_code("alice")
    halfway.open("/settings")
    callback = {}

    def hold(route):
        # Consent is remembered, so Pocket ID answers with the redirect that carries the code.
        callback["url"] = route.fetch(max_redirects=0).headers["location"]
        route.abort()

    halfway.page.route("**/authorize?**", hold)
    with halfway.page.expect_event("requestfailed"):
        halfway.begin()
    assert "/auth/callback?" in callback["url"]

    # A provider that accepts connections but never answers must not hang the app.
    frozen = person()
    frozen.open()
    stack.pocket_id.freeze(True)
    frozen.begin()
    frozen.sees("Pocket ID is not answering")
    stack.pocket_id.freeze(False)

    stack.pocket_id.stop()
    halfway.page.goto(callback["url"])
    halfway.sees("Pocket ID is not answering")
    assert halfway.path() == "/settings"
    halfway.shot("09-outage")

    # The existing session keeps working, even after the app restarts without its provider.
    stack.app.restart()
    alice.page.reload()
    alice.sees("Signed in as Alice Example")
    alice.type_garage("Outage garage")
    alice.button("Save").click()
    alice.sees("Saved.")

    # A new sign-in fails inside the app.
    visitor = person()
    visitor.open()
    visitor.begin()
    visitor.sees("Pocket ID is not answering")
    expect(visitor.button("Sign in with Pocket ID")).to_be_visible()

    # An operator gets in without Pocket ID, once per link.
    output = stack.app.manage("identity", "recovery-link", "--temporary-admin")
    link = output.strip().splitlines()[-1]
    operator, thief = person(), person()
    operator.page.goto(link)
    operator.button("Use recovery link").click()
    operator.sees("Session: recovery")
    assert "#" not in operator.page.url
    operator.shot("10-recovery-session")
    thief.page.goto(link)
    thief.button("Use recovery link").click()
    thief.sees("used, expired or not valid")

    # Sign-out completes locally and says what it could not do.
    alice.button("Sign out of Pocket ID too").click()
    alice.sees("Pocket ID did not answer")
    assert alice.session()["account"] is None

    # Pocket ID comes back with a new signing key. The app is not restarted.
    stack.pocket_id.start()
    alice.begin()
    alice.sees("Signed in as Alice Example")
    stack.pocket_id.rotate_keys()
    alice.button("Sign out", exact=True).click()
    alice.sees("You are signed out.")
    alice.begin()
    alice.sees("Signed in as Alice Example")
    alice.garage_shows("Outage garage")
