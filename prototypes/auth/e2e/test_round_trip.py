"""Discovery, passkey sign-in, return, reload, sign-out and re-authentication."""

import re

from playwright.sync_api import expect

from conftest import enroll_passkey


def test_passkey_round_trip_reload_and_sign_out(person, stack):
    alice = person()
    enroll_passkey(alice, "alice")

    # Return from the provider to the page where sign-in started.
    alice.open("/settings?tab=devices")
    expect(alice.button("Sign in with Pocket ID")).to_be_visible()
    alice.page.wait_for_timeout(500)  # The semantics tree is ready before the first paint.
    alice.shot("01-signed-out")
    alice.begin()
    alice.button("Continue to Odometrix prototype").wait_for()
    alice.shot("02-pocket-id-consent")
    alice.consent()
    alice.sees("Signed in as Alice Example")
    assert alice.path() == "/settings?tab=devices"
    alice.shot("03-signed-in")

    # A reload and a second tab reuse the cookie session.
    account = alice.session()["account"]["id"]
    alice.page.reload()
    alice.sees("Signed in as Alice Example")
    tab = alice.context.new_page()
    tab.goto(stack.app.url)
    expect(tab.get_by_text("Signed in as Alice Example").first).to_be_visible()
    tab.close()

    # Only opaque HttpOnly cookies and no tokens are kept in the browser.
    cookies = [c for c in alice.context.cookies(stack.app.url) if c["name"].startswith("odx_")]
    assert {c["name"] for c in cookies} == {"odx_session", "odx_csrf"}
    assert all(c["httpOnly"] and c["sameSite"] == "Lax" for c in cookies)
    stored = alice.page.evaluate("JSON.stringify([{...localStorage}, {...sessionStorage}])")
    assert "eyJ" not in stored
    assert stack.pocket_id.users["alice"] not in stored

    # Local sign-out leaves the Pocket ID session, so the next sign-in asks for nothing.
    alice.button("Sign out", exact=True).click()
    alice.sees("You are signed out.")
    alice.begin()
    alice.sees("Signed in as Alice Example")
    assert alice.session()["account"]["id"] == account

    # Provider sign-out ends both, so the next sign-in needs the passkey again.
    alice.button("Sign out of Pocket ID too").click()
    alice.page.wait_for_url(re.compile(r"/signed-out"))
    alice.sees("You are signed out.")
    alice.shot("04-signed-out-of-both")
    alice.begin()
    alice.button("Sign in with passkey").click()
    alice.sees("Signed in as Alice Example")
    assert alice.session()["account"]["id"] == account

    # Everything came from the two loopback origins and the app never broke its own CSP.
    assert alice.hosts <= {"app.localhost", "id.localhost"}
    assert alice.csp_errors == []


def test_back_button_after_sign_out_shows_no_account(person, stack):
    stack.pocket_id.add_person("faye")
    faye = person()

    def sign_out_and_go_back():
        faye.button("Sign out", exact=True).click()
        faye.sees("You are signed out.")
        faye.page.evaluate("history.back()")

    # The first sign-in shows consent, so Back opens an interaction that is already finished.
    faye.sign_in("faye", "/settings")
    sign_out_and_go_back()
    faye.page.wait_for_url(re.compile("//id.localhost.*/interaction/error"))

    # Later sign-ins pass straight through Pocket ID, so Back stays in the app.
    faye.open("/settings")
    faye.begin()
    faye.sees("Signed in as Faye Example")
    sign_out_and_go_back()
    faye.page.wait_for_timeout(1_000)
    assert "//app.localhost" in faye.page.url
    expect(faye.button("Sign in with Pocket ID")).to_be_visible()
    expect(faye.page.get_by_text("Signed in as")).to_have_count(0)


def test_shared_device_session_ends_with_the_browser(person, stack):
    alice = person()
    alice.use_login_code("alice")
    alice.open()
    alice.page.get_by_role("checkbox", name=re.compile("shared device")).click()
    alice.begin()
    alice.finish("Alice")
    alice.sees("Session: shared")
    cookie = next(c for c in alice.context.cookies(stack.app.url) if c["name"] == "odx_session")
    assert cookie["expires"] == -1
