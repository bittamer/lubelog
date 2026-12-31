import os
import re
import secrets
import time
from collections.abc import Callable, Iterator
from pathlib import Path
from typing import Any

import pytest
from playwright.sync_api import Browser, BrowserContext, Locator, expect, sync_playwright
from stack import Stack

expect.set_options(timeout=15_000)
SHOTS = os.environ.get("ODX_SCREENSHOTS")
# Reads every answer the app's own code receives. The browser's log outlives a navigation, which
# a response body does not.
WATCH_ANSWERS = """
  const send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.send = function (...body) {
    this.addEventListener('load', () => {
      const text = this.response instanceof ArrayBuffer
        ? new TextDecoder().decode(this.response) : String(this.response);
      const token = /eyJ[\\w-]{10,}\\.eyJ[\\w-]{10,}/.test(text);
      console.debug('odx-answer', token ? 'TOKEN' : 'clean', this.responseURL);
    });
    return send.apply(this, body);
  };
"""


class Person:
    """One person's phone browser, driven through what the app and Pocket ID show."""

    def __init__(self, stack: Stack, context: BrowserContext, name: str) -> None:
        self.stack, self.context, self.name = stack, context, name
        self.answers: list[str] = []
        context.add_init_script(WATCH_ANSWERS)
        context.set_default_timeout(15_000)
        self.page = context.new_page()
        self.page.on("console", self._note)

    def _note(self, message: Any) -> None:
        if message.text.startswith("odx-answer"):
            self.answers.append(message.text)

    def button(self, name: str) -> Locator:
        return self.page.get_by_role("button", name=name, exact=True)

    def enter(self, label: str | re.Pattern[str], text: str) -> None:
        """Keys pressed while Flutter opens its text input get lost, so look at what arrived."""
        box = self.page.get_by_role("textbox", name=label, exact=True)
        for _ in range(3):
            box.click()
            # Until then keys reach the field before it.
            expect(box).to_be_focused()
            self.page.wait_for_timeout(100)
            self.page.keyboard.press("ControlOrMeta+a")
            self.page.keyboard.type(text, delay=15)
            if box.input_value() == text:
                return
        raise AssertionError(f"{label} holds {box.input_value()!r}")

    def sees(self, text: str) -> None:
        # Apart from the copy Flutter announces to screen readers.
        shown = self.page.locator("flt-semantics-host").get_by_text(text)
        expect(shown.first).to_be_visible()

    def at(self, path: str) -> None:
        expect(self.page).to_have_url(self.stack.app.url + path)
        self.ready()

    def ready(self) -> None:
        expect(self.page.locator("#boot")).to_have_count(0, timeout=30_000)
        # Flutter paints a canvas. This hidden button turns on the tree assistive tools use.
        placeholder = self.page.locator("flt-semantics-placeholder")
        if placeholder.count():
            placeholder.dispatch_event("click")

    def open(self, path: str = "/") -> None:
        self.page.goto(self.stack.app.url + path)
        self.ready()

    def enter_pocket_id(self) -> None:
        """Sign in to Pocket ID itself with a login code its administrator issued."""
        self.page.goto(self.stack.pocket_id.login_link(self.name))
        self.button("Sign in").click()
        done = re.compile(r"/(settings|signup)/")
        stay = self.button("Stay signed in")
        deadline = time.monotonic() + 15
        while not done.search(self.page.url):
            assert time.monotonic() < deadline, self.page.url
            if stay.is_visible():
                stay.click()
                self.page.wait_for_url(done)
            self.page.wait_for_timeout(100)

    def add_passkey(self) -> None:
        """Give this browser a passkey. Pocket ID asks for one to confirm who is there."""
        devices = self.context.new_cdp_session(self.page)
        devices.send("WebAuthn.enable")
        options = {
            "protocol": "ctap2",
            "transport": "internal",
            "hasResidentKey": True,
            "hasUserVerification": True,
            "isUserVerified": True,
            "automaticPresenceSimulation": True,
        }
        devices.send("WebAuthn.addVirtualAuthenticator", {"options": options})
        self.page.goto(f"{self.stack.pocket_id.url}/signup/add-passkey")
        self.button("Add passkey").click()
        self.page.wait_for_url(re.compile(r"/settings/"))

    def leave_for_pocket_id(self) -> None:
        self.button("Sign in with Pocket ID").click()

    def consent(self) -> None:
        self.button("Continue to Odometrix").click()

    def sign_in(self, path: str = "/") -> None:
        """The whole first visit: Pocket ID, the app, consent and back."""
        self.enter_pocket_id()
        self.open(path)
        self.at("/sign-in")
        self.leave_for_pocket_id()
        self.consent()
        self.at(path)

    def recall_proof(self) -> None:
        """Let the session's proof grow old, without waiting ten minutes."""
        name = self.session()["user"]["username"]
        self.stack.app.execute(
            "UPDATE accounts_usersession SET reauthenticated_at = now() - interval '11 minutes' "
            "WHERE user_id = (SELECT id FROM accounts_user WHERE username = %s)",
            name,
        )

    def session(self) -> Any:
        return self.context.request.get(f"{self.stack.app.url}/api/v1/auth/session/").json()

    def garage(self) -> Any:
        url = f"{self.stack.app.url}/api/v1/garages/"
        return self.context.request.get(url).json()["personal_garage"]

    def wait_until_signed_out(self) -> None:
        deadline = time.monotonic() + 15
        while self.session()["user"] is not None:
            assert time.monotonic() < deadline, "the session did not end"
            time.sleep(0.2)

    def shot(self, name: str) -> None:
        if SHOTS:
            time.sleep(0.8)  # The canvas has no event for "animation finished".
            self.page.screenshot(path=Path(SHOTS) / f"{name}.png")


NewPerson = Callable[..., Person]


@pytest.fixture(scope="session")
def stack() -> Iterator[Stack]:
    with Stack() as running:
        yield running


@pytest.fixture(scope="session")
def browser() -> Iterator[Browser]:
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(executable_path=os.environ.get("CHROMIUM_PATH"))
        yield browser
        browser.close()


@pytest.fixture
def person(stack: Stack, browser: Browser) -> Iterator[NewPerson]:
    """Somebody new at Pocket ID, or another browser of the person passed as [same]."""
    people: list[Person] = []

    def create(same: Person | None = None, theme: str = "dark") -> Person:
        name = same.name if same else f"p{secrets.token_hex(4)}"
        if not same:
            stack.pocket_id.add_person(name)
        context = browser.new_context(
            viewport={"width": 393, "height": 852},
            is_mobile=True,
            has_touch=True,
            color_scheme=theme,  # type: ignore[arg-type]
        )
        people.append(Person(stack, context, name))
        return people[-1]

    yield create
    for somebody in people:
        somebody.context.close()
        app = [answer for answer in somebody.answers if stack.app.url in answer]
        assert app, "the watcher saw nothing"
        assert not [answer for answer in app if "TOKEN" in answer]
