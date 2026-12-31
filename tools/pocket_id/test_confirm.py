"""Confirming who is there at Pocket ID, before a sensitive action."""

import re

from conftest import NewPerson
from playwright.sync_api import expect
from stack import Stack


def test_a_passkey_confirms_before_other_sessions_end(person: NewPerson, stack: Stack) -> None:
    sari = person()
    sari.enter_pocket_id()
    sari.add_passkey()
    sari.open()
    sari.leave_for_pocket_id()
    sari.consent()
    sari.at("/")
    elsewhere = person(same=sari)
    elsewhere.enter_pocket_id()
    elsewhere.open()
    elsewhere.leave_for_pocket_id()
    elsewhere.at("/")
    before = sari.session()
    sari.recall_proof()

    sari.open("/settings/sessions")
    sari.button("Sign out other devices").click()
    sari.sees("Confirm it’s you")
    sari.shot("oidc-confirm")
    # Changing one's mind at Pocket ID keeps both sessions.
    sari.button("Confirm with Pocket ID").click()
    expect(sari.page).to_have_url(re.compile(r"//id\.localhost"))
    sari.page.get_by_text("Cancel", exact=True).click()  # A link on that page.
    sari.at("/settings/sessions?identity=access_denied")
    sari.sees("You didn’t confirm, so nothing changed.")
    assert elsewhere.session()["user"] is not None

    # Pocket ID remembers the person, and asks for the passkey all the same.
    sari.button("Sign out other devices").click()
    sari.button("Confirm with Pocket ID").click()
    sari.button("Continue with passkey").click()
    sari.at("/settings/sessions?identity=confirmed")
    sari.sees("You’re confirmed")
    after = sari.session()
    assert after["recently_authenticated"] is True
    assert (after["user"], after["session_method"]) == (before["user"], "oidc")
    assert elsewhere.session()["user"] is not None
    sari.button("Sign out other devices").click()
    sari.sees("Your other devices are signed out.")
    assert elsewhere.session()["user"] is None
    assert sari.session()["user"] is not None

    # The renewed session is the one Pocket ID ends.
    stack.pocket_id.end_sessions(sari.name)
    sari.wait_until_signed_out()


def test_somebody_else_at_pocket_id_confirms_nothing(person: NewPerson, stack: Stack) -> None:
    sari, budi = person(), person()
    sari.sign_in()
    before = sari.session()
    accounts = stack.app.count("accounts_user")
    # The same browser, where Budi has signed in to Pocket ID since.
    sari.context.clear_cookies(domain="id.localhost")
    sari.name, own = budi.name, sari.name
    sari.enter_pocket_id()
    sari.add_passkey()
    sari.name = own
    sari.recall_proof()
    sari.open("/settings/sessions")
    # Only one session exists, so ask through the API the way the app does.
    api = f"{stack.app.url}/api/v1/auth/oidc/reauthenticate/"
    answer = sari.context.request.post(
        api,
        data={"return_to": "/settings/sessions"},
        headers={"X-CSRFToken": sari.session()["csrf_token"]},
    )
    sari.page.goto(answer.json()["authorization_url"])
    sari.button("Continue with passkey").click()
    sari.consent()
    sari.at("/settings/sessions?identity=different_account")
    sari.sees("That was a different Pocket ID account")
    after = sari.session()
    assert after["user"] == before["user"]
    assert after["recently_authenticated"] is False
    assert stack.app.count("accounts_user") == accounts
    budi.open()


def test_a_first_sign_in_leads_to_a_vehicle_that_only_a_passkey_deletes(
    person: NewPerson, stack: Stack
) -> None:
    """The account has no password in this mode, so Pocket ID is the only recent proof."""
    sari = person()
    sari.enter_pocket_id()
    sari.add_passkey()
    sari.open("/vehicles/new")
    sari.at("/sign-in")
    sari.leave_for_pocket_id()
    sari.consent()
    sari.at("/vehicles/new")
    sari.enter(re.compile("^Name"), "XSR 155")
    sari.button("Motorcycle").click()
    sari.button("Combustion").click()
    sari.button("Save vehicle").click()
    api = f"{stack.app.url}/api/v1/garages/{sari.garage()['id']}/vehicles/"

    def vehicles() -> list[str]:
        rows = sari.context.request.get(api).json()["vehicles"]
        return [row["id"] for row in rows]

    expect(sari.page).not_to_have_url(re.compile("/new$"))
    [vehicle] = vehicles()
    sari.open()
    sari.button("Add").click()
    sari.page.get_by_role("button", name="Odometer A reading on its own").click()
    sari.enter(re.compile("^Reading"), "18742")
    sari.button("Save reading").click()
    sari.sees("Odometer: 18,742\u00a0km")
    sari.recall_proof()

    sheet = f"/vehicles/{vehicle}/delete"
    sari.open(sheet)
    sari.button("Delete XSR 155 permanently").click()
    sari.sees("Pocket ID asks you to sign in again")
    sari.shot("oidc-delete")
    assert vehicles() == [vehicle], "nothing happens before the proof"
    sari.button("Confirm with Pocket ID").click()
    expect(sari.page).to_have_url(re.compile(r"//id\.localhost"))
    sari.page.get_by_text("Cancel", exact=True).click()
    sari.at(f"{sheet}?identity=access_denied")
    sari.sees("You didn’t confirm, so nothing changed.")
    assert vehicles() == [vehicle]

    sari.button("Delete XSR 155 permanently").click()
    sari.button("Confirm with Pocket ID").click()
    sari.button("Continue with passkey").click()
    sari.at(f"{sheet}?identity=confirmed")
    # Coming back deletes nothing by itself. The owner says so once more.
    assert vehicles() == [vehicle]
    sari.button("Delete XSR 155 permanently").click()
    sari.at("/vehicles")
    assert vehicles() == []
    records = api.replace("/vehicles/", "/records/")
    assert sari.context.request.get(records).json()["records"] == []
