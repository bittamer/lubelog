"""A phone-sized browser that signs in and notes every console error and foreign request."""

import os
import re
import subprocess
import time
from collections.abc import Callable
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit

from playwright.sync_api import BrowserContext, Locator, Page, Request, expect

ORIGIN = os.environ["ODX_E2E_ORIGIN"]
PASSWORD = os.environ["ODX_E2E_PASSWORD"]
SHOTS = os.environ.get("ODX_SCREENSHOTS")
HOME = re.compile(re.escape(ORIGIN) + r"/$")
SIGN_IN = re.compile(re.escape(ORIGIN) + r"/sign-in$")
# Chromium logs every 401 and 403 as a console error. Only deliberate refusals may appear.
REFUSAL = re.compile(r"Failed to load resource: .*status of 40[13]")
# Chromium is retiring this event, and a script that Django ships for its forms still listens to it.
UNLOAD = re.compile(
    r"^Permissions policy violation: unload is not allowed .*/admin/RelatedObjectLookups\.js$"
)

# What Firefox says about the renderer's own questions to WebGL and about scrolling text fields.
FIREFOX = re.compile(
    r"^\[JavaScript Warning: \"(WEBGL_debug_renderer_info|WebGL warning: getParameter"
    r"|This site appears to use a scroll-linked)"
)


@dataclass
class Phone:
    context: BrowserContext
    page: Page
    console: list[str] = field(default_factory=list)
    foreign: list[str] = field(default_factory=list)
    refusals_expected: bool = False
    username: str = "owner"
    vehicle: str = ""  # The ID of its only vehicle, for tests that need one.

    def watch(self, page: Page) -> None:
        def on_console(message: object) -> None:
            text = getattr(message, "text", "")
            if getattr(message, "type", "") not in {"error", "warning"}:
                return
            address = (getattr(message, "location", None) or {}).get("url", "")
            said = f"{text} {address}".rstrip()
            if UNLOAD.search(said) or FIREFOX.search(said):
                return
            if not (self.refusals_expected and REFUSAL.search(text)):
                self.console.append(said)

        page.on("console", on_console)
        page.on("pageerror", lambda error: self.console.append(f"{error}\n{error.stack}"))

    def on_request(self, request: Request) -> None:
        parts = urlsplit(request.url)
        if parts.scheme in {"blob", "data"}:
            return
        if f"{parts.scheme}://{parts.netloc}" != ORIGIN:
            self.foreign.append(request.url)

    def open(self, path: str = "/", page: Page | None = None) -> None:
        page = page or self.page
        page.goto(ORIGIN + path)
        self.ready(page)

    def ready(self, page: Page | None = None) -> None:
        page = page or self.page
        expect(page.locator("#boot")).to_have_count(0, timeout=30_000)
        # Flutter paints a canvas. This hidden button turns on the tree assistive tools use.
        page.locator("flt-semantics-placeholder").dispatch_event("click")

    def enter(self, label: str | re.Pattern[str], text: str) -> None:
        """Replace what a field holds. On a busy computer, keys pressed while Flutter still opens
        its text input get lost, so look at what arrived."""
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

    def type_credentials(self, password: str = PASSWORD) -> None:
        """Use the phone keyboard's own path: fill, Next, fill, Done."""
        self.enter("Username", self.username)
        self.page.keyboard.press("Enter")
        expect(self.page.get_by_role("textbox", name="Password")).to_be_focused()
        self.page.keyboard.press("ControlOrMeta+a")
        self.page.keyboard.type(password, delay=15)

    def sign_in(self) -> None:
        self.type_credentials()
        self.page.keyboard.press("Enter")
        expect(self.page).to_have_url(HOME)
        expect(self.button("Add")).to_be_visible()

    def button(self, name: str) -> Locator:
        return self.page.get_by_role("button", name=name, exact=True)

    def care(self, count: int | None = None) -> Locator:
        """Care in the bar, whose name ends with how much needs attention. Any [count] will do
        unless one is given."""
        some = r"(, \d+ needs? attention)?"
        exactly = f", {count} need{'s' if count == 1 else ''} attention" if count else ""
        ending = some if count is None else exactly
        return self.page.get_by_role("button", name=re.compile(f"^Care{ending}$"))

    def sign_out(self) -> None:
        self.button("Settings").click()
        self.button("Sign out").click()
        expect(self.page).to_have_url(SIGN_IN)

    def fetch(self, path: str) -> Any:
        """Ask the server directly. The connection may have idled long enough for it to hang up."""
        return self.context.request.get(ORIGIN + path, max_retries=2).json()

    def shot(self, name: str) -> None:
        if SHOTS:
            time.sleep(0.8)  # The canvas has no event for "animation finished".
            self.page.screenshot(path=Path(SHOTS) / f"{name}.png")


NewPhone = Callable[..., Phone]


def compose(*arguments: str) -> str:
    """Run Docker Compose against the installation under test."""
    return subprocess.run(
        ["docker", "compose", *arguments], check=True, capture_output=True, text=True
    ).stdout


def add_account(username: str) -> None:
    """A second person on this installation. No sign-up exists, so use the operator's shell."""
    script = (
        "from os import environ; from apps.accounts.models import User;"
        f"User.objects.create_user({username!r}, environ['PASSWORD'])"
    )
    environment = f"PASSWORD={PASSWORD}"
    compose("exec", "-T", "--env", environment, "web", "python", "manage.py", "shell", "-c", script)


def make_proof_old(username: str) -> None:
    """Let the account's sessions need a confirmation again, without waiting ten minutes."""
    script = (
        "from datetime import timedelta; from django.utils import timezone;"
        "from apps.accounts.models import UserSession;"
        f"UserSession.objects.filter(user__username={username!r})"
        ".update(reauthenticated_at=timezone.now() - timedelta(minutes=11))"
    )
    compose("exec", "-T", "web", "python", "manage.py", "shell", "-c", script)


def said(page: Page, text: str | re.Pattern[str]) -> Locator:
    """A message on the screen, apart from the copy Flutter announces to screen readers."""
    return page.locator("flt-semantics-host").get_by_text(text)


def pending(page: Page) -> Locator:
    """Match the status without also matching the monthly Recorded spending heading."""
    return said(page, re.compile(r"\bPending\b"))


def status(phone: Phone, path: str) -> int:
    return phone.context.request.get(ORIGIN + path).status


def eventually(check: Callable[[], bool], seconds: float = 20) -> None:
    """Poll work the page does not announce. Playwright's own wait does not await promises."""
    deadline = time.monotonic() + seconds
    while not check():
        assert time.monotonic() < deadline, "it never happened"
        time.sleep(0.1)
