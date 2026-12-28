import os
import re
from collections.abc import Callable, Iterator
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit

import pytest
from playwright.sync_api import BrowserContext, Page, Playwright, expect, sync_playwright

from stack import Stack

expect.set_options(timeout=15_000)
SHOTS = os.environ.get("ODX_SCREENSHOTS")


class Person:
    """One browser profile, driven through visible controls of the app and of Pocket ID."""

    def __init__(self, stack: Stack, context: BrowserContext):
        self.stack = stack
        self.context = context
        context.set_default_timeout(15_000)
        self.page: Page = context.new_page()
        self.hosts: set[str] = set()
        self.csp_errors: list[str] = []
        context.on("request", lambda request: self.hosts.add(urlsplit(request.url).hostname or ""))
        context.on("console", self._console)

    def _console(self, message: Any) -> None:
        if "Content Security Policy" in message.text and "app.localhost" in (
            message.location.get("url", "")
        ):
            self.csp_errors.append(message.text)

    def add_authenticator(self) -> None:
        """Attach a virtual platform authenticator. Pocket ID still runs its real ceremony."""
        session = self.context.new_cdp_session(self.page)
        session.send("WebAuthn.enable")
        options = {
            "protocol": "ctap2",
            "transport": "internal",
            "hasResidentKey": True,
            "hasUserVerification": True,
            "isUserVerified": True,
        }
        session.send("WebAuthn.addVirtualAuthenticator", {"options": options})

    def use_login_code(self, user: str) -> None:
        """Sign in to Pocket ID itself with an operator-issued login code."""
        self.page.goto(self.stack.pocket_id.login_code_url(user))
        self.button("Sign in", exact=True).click()
        done = re.compile(r"/(settings|signup)/")
        stay = self.button("Stay signed in", exact=True)
        for _ in range(100):  # Pocket ID asks only once per browser.
            if done.search(self.page.url):
                return
            if stay.is_visible():
                stay.click()
                self.page.wait_for_url(done)
                return
            self.page.wait_for_timeout(100)
        raise AssertionError(f"Pocket ID did not finish the login code at {self.page.url}")

    def button(self, name: str, *, exact: bool = False) -> Any:
        return self.page.get_by_role("button", name=name, exact=exact)

    def open(self, path: str = "/") -> None:
        self.page.goto(f"{self.stack.app.url}{path}")

    def begin(self) -> None:
        self.button("Sign in with Pocket ID").click()

    def consent(self) -> None:
        self.button("Continue to Odometrix prototype").click()

    def finish(self, name: str) -> None:
        """Arrive back in the app. Pocket ID asks for consent only the first time."""
        arrived = self.page.get_by_text(f"Signed in as {name} Example")
        consent = self.button("Continue to Odometrix prototype")
        expect(arrived.or_(consent).first).to_be_visible()
        if consent.is_visible():
            consent.click()
        expect(arrived.first).to_be_visible()

    def sees(self, text: str) -> None:
        expect(self.page.get_by_text(text).first).to_be_visible()

    def type_garage(self, text: str) -> None:
        """Type like a person. Playwright's fill() bypasses Flutter's text editing."""
        self.page.get_by_role("textbox", name="Garage name").click()
        self.page.keyboard.press("ControlOrMeta+A")
        self.page.keyboard.type(text)
        self.page.wait_for_function(
            "text => Object.keys(localStorage).some(k => "
            "k.startsWith('odx.draft.') && localStorage.getItem(k) === text)",
            arg=text,
        )

    def garage_shows(self, value: str) -> None:
        field = self.page.get_by_role("textbox", name="Garage name")
        field.click()  # Flutter fills in the DOM value only while the field has focus.
        expect(field).to_have_value(value)

    def path(self) -> str:
        parts = urlsplit(self.page.url)
        return parts.path + (f"?{parts.query}" if parts.query else "")

    def sign_in(self, user: str, path: str = "/") -> None:
        self.use_login_code(user)
        self.open(path)
        self.begin()
        self.finish(user.capitalize())

    def session(self) -> dict[str, Any]:
        """Ask the server directly, with this profile's cookies."""
        return self.context.request.get(f"{self.stack.app.url}/api/v1/auth/session").json()

    def wait_until_signed_out(self) -> None:
        for _ in range(75):
            if self.session()["account"] is None:
                return
            self.page.wait_for_timeout(200)
        raise AssertionError("the session did not end")

    def shot(self, name: str) -> None:
        if SHOTS:
            Path(SHOTS).mkdir(parents=True, exist_ok=True)
            self.page.screenshot(path=Path(SHOTS) / f"{name}.png")


def enroll_passkey(someone: Person, user: str) -> None:
    someone.add_authenticator()
    someone.use_login_code(user)
    someone.page.wait_for_url("**/signup/add-passkey")
    someone.button("Add passkey").click()
    someone.page.wait_for_url(lambda url: "/signup/add-passkey" not in url)


@pytest.fixture(scope="module")
def stack() -> Iterator[Stack]:
    with Stack() as running:
        yield running


@pytest.fixture(scope="module")
def playwright() -> Iterator[Playwright]:
    with sync_playwright() as instance:
        yield instance


@pytest.fixture(scope="module")
def chromium(playwright: Playwright) -> Iterator[Any]:
    browser = playwright.chromium.launch()
    yield browser
    browser.close()


@pytest.fixture
def person(stack: Stack, chromium: Any) -> Iterator[Callable[..., Person]]:
    contexts: list[BrowserContext] = []

    def build(**options: Any) -> Person:
        context = chromium.new_context(viewport={"width": 412, "height": 840}, **options)
        contexts.append(context)
        return Person(stack, context)

    yield build
    for context in contexts:
        context.close()
