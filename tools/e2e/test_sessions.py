"""Shared devices, other sessions, the password and recovery in the running installation."""

import re
from collections.abc import Callable
from typing import Any

from phone import (
    HOME,
    ORIGIN,
    PASSWORD,
    SIGN_IN,
    NewPhone,
    Phone,
    compose,
    make_proof_old,
    said,
    status,
)
from playwright.sync_api import expect

NewOwner = Callable[..., Phone]
NEW_PASSWORD = "another-Passphrase-77"


def session(phone: Phone) -> Any:
    return phone.context.request.get(f"{ORIGIN}/api/v1/auth/session/").json()


def confirm(phone: Phone) -> None:
    expect(said(phone.page, "Confirm it’s you")).to_be_visible()
    phone.enter("Password", PASSWORD)
    phone.button("Continue").click()


def test_a_shared_device_and_ending_other_sessions(
    new_owner: NewOwner, new_phone: NewPhone
) -> None:
    phone = new_owner()
    phone.refusals_expected = True
    kiosk = new_phone("light")
    kiosk.username = phone.username
    kiosk.open("/")
    choice = kiosk.page.get_by_role("checkbox", name=re.compile("This is a shared device"))
    expect(choice).not_to_be_checked()
    choice.click()
    expect(choice).to_be_checked()
    kiosk.sign_in()
    assert session(kiosk)["is_shared_device"] is True
    cookies = {cookie["name"]: cookie for cookie in kiosk.context.cookies(ORIGIN)}
    left = cookies["odx_session"]["expires"] - kiosk.page.evaluate("Date.now() / 1000")
    assert 0 < left <= 3600

    make_proof_old(phone.username)
    phone.open("/settings/sessions")
    expect(phone.page.get_by_text("Shared device")).to_be_visible()
    phone.shot("sessions-dark")
    phone.button("Sign out other devices").click()
    expect(said(phone.page, "Confirm it’s you")).to_be_visible()
    phone.shot("sessions-confirm-dark")
    phone.page.go_back()
    expect(said(phone.page, "You didn’t confirm")).to_be_visible()
    assert status(kiosk, "/api/v1/me/") == 200

    phone.button("Sign out other devices").click()
    confirm(phone)
    expect(said(phone.page, "Your other devices are signed out.")).to_be_visible()
    assert status(kiosk, "/api/v1/me/") == 401
    assert status(phone, "/api/v1/me/") == 200


def test_a_new_password_replaces_the_old_one(new_owner: NewOwner, new_phone: NewPhone) -> None:
    phone = new_owner()
    phone.open("/settings/sessions")
    phone.enter("New password", NEW_PASSWORD)
    phone.button("Change password").click()
    expect(said(phone.page, "Your password is changed.")).to_be_visible()
    # The new key and token work without a reload.
    phone.page.get_by_role("button", name="Settings", exact=True).last.click()
    phone.button("Sign out").click()
    expect(phone.page).to_have_url(SIGN_IN)
    other = new_phone()
    other.username = phone.username
    other.refusals_expected = True
    other.open("/")
    other.type_credentials()
    other.page.keyboard.press("Enter")
    expect(said(other.page, "don’t match")).to_be_visible()
    other.type_credentials(NEW_PASSWORD)
    other.page.keyboard.press("Enter")
    expect(other.page).to_have_url(HOME)


def test_an_operator_recovers_an_administrator(new_phone: NewPhone) -> None:
    # A temporary one, because the other tests keep using the first.
    command = ("exec", "-T", "web", "python", "manage.py", "recover_admin")
    link = compose(*command, "--temporary", "rescue").strip().splitlines()[-1]
    assert link.startswith(f"{ORIGIN}/auth/recovery?token=")
    path = link.removeprefix(ORIGIN)
    phone = new_phone()
    phone.open(path)
    phone.shot("recovery-dark")
    phone.button("Use recovery link").click()
    expect(phone.page).to_have_url(HOME)
    assert session(phone)["user"]["is_administrator"] is True
    phone.page.reload()
    phone.ready()
    expect(phone.page).to_have_url(HOME)

    again = new_phone("light")
    again.refusals_expected = True
    again.open(path)
    again.button("Use recovery link").click()
    expect(said(again.page, "expired or was already used")).to_be_visible()
    again.button("Go to sign in").click()
    expect(again.page).to_have_url(SIGN_IN)
