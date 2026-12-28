"""The production shape: HTTPS at a proxy, plain HTTP behind it, in every engine.

Virtual passkeys need Chromium, so Firefox and WebKit sign in to Pocket ID with a login code.
WebKit also needs HTTPS because it drops Pocket ID's Secure cookies on plain-HTTP loopback.
"""

import re

import pytest

from conftest import Person, enroll_passkey
from stack import Stack


@pytest.fixture(scope="module")
def stack():
    with Stack(tls=True) as running:
        yield running


@pytest.mark.parametrize("engine", ["chromium", "firefox", "webkit"])
def test_round_trip(stack, playwright, engine):
    arguments = ["--ignore-certificate-errors"] if engine == "chromium" else []
    browser = getattr(playwright, engine).launch(args=arguments)
    try:
        context = browser.new_context(
            viewport={"width": 412, "height": 840}, ignore_https_errors=True
        )
        visitor = Person(stack, context)
        stack.pocket_id.add_person(engine)
        if engine == "chromium":
            enroll_passkey(visitor, engine)
        else:
            visitor.use_login_code(engine)
        visitor.open("/settings?tab=devices")
        visitor.begin()
        visitor.finish(engine.capitalize())
        assert visitor.path() == "/settings?tab=devices"
        cookies = {c["name"]: c for c in context.cookies(stack.app.url)}
        for name in ("__Host-odx_session", "__Host-odx_csrf"):
            assert cookies[name]["secure"] and cookies[name]["httpOnly"]
        visitor.page.reload()
        visitor.sees("Signed in as")
        # A change passes CSRF although Django itself only sees plain HTTP.
        visitor.type_garage(f"{engine} garage")
        visitor.button("Save").click()
        visitor.sees("Saved.")
        visitor.button("Sign out of Pocket ID too").click()
        visitor.page.wait_for_url(re.compile(r"/signed-out"))
        visitor.sees("You are signed out.")
        assert visitor.session()["account"] is None
    finally:
        browser.close()


def test_backchannel_logout_reaches_the_app_through_tls(stack, playwright):
    browser = playwright.chromium.launch(args=["--ignore-certificate-errors"])
    try:
        erin = Person(stack, browser.new_context(ignore_https_errors=True))
        stack.pocket_id.add_person("erin")
        erin.sign_in("erin")
        user = stack.pocket_id.users["erin"]
        stack.pocket_id.api("DELETE", f"/admin/users/{user}/sessions")
        erin.wait_until_signed_out()
    finally:
        browser.close()
