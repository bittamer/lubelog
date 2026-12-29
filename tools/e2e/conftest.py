import os
from collections.abc import Callable, Iterator
from uuid import uuid4

import pytest
from phone import NewPhone, Phone, add_account
from playwright.sync_api import Browser, sync_playwright


@pytest.fixture(scope="session")
def browser() -> Iterator[Browser]:
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(executable_path=os.environ.get("CHROMIUM_PATH"))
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
def new_phone(browser: Browser) -> Iterator[NewPhone]:
    phones: list[Phone] = []

    def create(
        theme: str = "dark", width: int = 393, height: int = 852, **options: object
    ) -> Phone:
        context = browser.new_context(
            viewport={"width": width, "height": height},
            device_scale_factor=2,
            is_mobile=True,
            has_touch=True,
            color_scheme=theme,  # type: ignore[arg-type]
            **options,  # type: ignore[arg-type]
        )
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
