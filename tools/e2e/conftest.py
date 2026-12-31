import os
import re
from collections.abc import Callable, Iterator
from pathlib import Path
from typing import Any
from uuid import uuid4

import pytest
from phone import NewPhone, Phone, add_account
from playwright.sync_api import Browser, sync_playwright

# Firefox and WebKit stand in for desktop browsers. WebKit on Linux is not Safari.
ENGINE = os.environ.get("ODX_BROWSER", "chromium")


@pytest.fixture(scope="session")
def browser() -> Iterator[Browser]:
    with sync_playwright() as playwright:
        engine = getattr(playwright, ENGINE)
        path = os.environ.get("CHROMIUM_PATH") if ENGINE == "chromium" else None
        browser = engine.launch(executable_path=path)
        yield browser
        browser.close()


@pytest.fixture
def new_owner(new_phone: NewPhone) -> Callable[..., Phone]:
    """A signed-in phone whose account and garage no other test shares."""

    def create(*arguments: object, **options: object) -> Phone:
        phone = new_phone(*arguments, **options)
        phone.username = f"rider-{uuid4().hex[:8]}"
        add_account(phone.username)
        phone.open("/")
        phone.sign_in()
        return phone

    return create


@pytest.fixture
def new_phone(browser: Browser, tmp_path: Path) -> Iterator[NewPhone]:
    phones: list[Phone] = []

    def create(
        theme: str = "dark",
        width: int = 393,
        height: int = 852,
        intercepts: bool = False,
        **options: object,
    ) -> Phone:
        """[intercepts] is for a test that calls page.route or unroute while the app is open.
        Playwright switches interception on in every worker, and the one with the database may
        never answer that. A route from the start, which matches nothing, leaves it on."""
        looks: dict[str, Any] = {
            "viewport": {"width": width, "height": height},
            "device_scale_factor": 2,
            "is_mobile": True,
            "has_touch": True,
            "color_scheme": theme,
            **options,
        }
        if ENGINE == "firefox":
            del looks["is_mobile"]  # It has no phone mode.
        if ENGINE == "webkit":  # Its other contexts are private windows, without storage of files.
            profile = tmp_path / f"profile-{len(phones)}"
            context = browser.browser_type.launch_persistent_context(profile, **looks)
        else:
            context = browser.new_context(**looks)
        if intercepts:
            context.route(re.compile("^nothing:"), lambda route: route.abort())
        phone = Phone(context, context.new_page())
        context.on("request", phone.on_request)
        context.on("page", phone.watch)
        phone.watch(phone.page)
        phones.append(phone)
        return phone

    yield create
    for phone in phones:
        phone.context.close()
        assert phone.console == []
        assert phone.foreign == []
