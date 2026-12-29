"""Sign-in, denial and sign-out against Pocket ID 3.5.0. Run with tools/pocket-id.sh."""

import re

import requests
from conftest import NewPerson
from playwright.sync_api import expect
from stack import GROUP, Stack


def test_first_and_repeated_sign_ins_open_one_garage(person: NewPerson, stack: Stack) -> None:
    accounts, garages = stack.app.count("accounts_user"), stack.app.count("garages_garage")
    sari = person()
    sari.enter_pocket_id()
    sari.open("/settings/about")
    sari.at("/sign-in")
    sari.shot("oidc-sign-in")
    sari.leave_for_pocket_id()
    sari.consent()
    sari.at("/settings/about")  # The page asked for before signing in.
    session, garage = sari.session(), sari.garage()
    assert session["session_method"] == "oidc"
    assert session["user"]["username"] == sari.name
    assert session["user"]["email"] == f"{sari.name}@example.test"
    assert garage["role"] == "owner"
    assert stack.app.count("accounts_user") == accounts + 1
    assert stack.app.count("garages_garage") == garages + 1
    cookies = {cookie["name"]: cookie for cookie in sari.context.cookies(stack.app.url)}
    assert cookies["odx_session"]["httpOnly"]
    assert sari.page.evaluate("document.cookie") == ""
    assert "eyJ" not in str(sari.page.evaluate("({...localStorage, ...sessionStorage})"))

    # The service worker now controls the page. The callback must still reach Django.
    sari.page.reload()
    sari.ready()
    sari.page.wait_for_function("navigator.serviceWorker.controller !== null")
    sari.open("/settings")
    sari.button("Sign out").click()
    sari.at("/sign-in")
    # Pocket ID remembers both the person and the consent. Its name claim joins first and last name.
    stack.pocket_id.change_person(
        sari.name, firstName="Sari", lastName="Baru", email="moved@example.test"
    )
    sari.leave_for_pocket_id()
    sari.at("/")
    changed = sari.session()["user"]
    assert changed == {
        **session["user"],
        "display_name": "Sari Baru",
        "email": "moved@example.test",
    }
    assert sari.garage() == garage

    second = person(same=sari)
    second.enter_pocket_id()
    second.open()
    second.leave_for_pocket_id()
    second.at("/")
    assert (second.session()["user"], second.garage()) == (changed, garage)
    assert stack.app.count("accounts_user") == accounts + 1
    assert stack.app.count("garages_garage") == garages + 1


def test_cancelling_at_pocket_id_creates_nothing(person: NewPerson, stack: Stack) -> None:
    sari = person(theme="light")
    before = stack.app.count("accounts_user")
    sari.enter_pocket_id()
    sari.open()
    sari.leave_for_pocket_id()
    sari.page.get_by_text("Don’t allow").click()
    sari.at("/sign-in?notice=access_denied")
    sari.sees("You cancelled signing in with Pocket ID")
    sari.shot("oidc-cancelled")
    assert sari.session()["user"] is None
    assert stack.app.count("accounts_user") == before
    sari.leave_for_pocket_id()
    sari.consent()
    sari.at("/")
    assert sari.session()["user"]["username"] == sari.name


def test_the_group_rule_refuses_strangers_and_withheld_groups(
    person: NewPerson, stack: Stack
) -> None:
    member, stranger, secretive = person(), person(), person()
    stack.pocket_id.set_group(member.name, secretive.name)
    before = stack.app.count("accounts_user")
    stack.app.restart(ODX_OIDC_ALLOWED_GROUP=GROUP)
    try:
        for refused in (stranger, secretive):
            refused.enter_pocket_id()
            refused.open()
            refused.leave_for_pocket_id()
            if refused is secretive:
                refused.page.get_by_role("checkbox", name=re.compile("Groups")).click()
            refused.consent()
            refused.at("/sign-in?notice=not_allowed")
            refused.sees("isn’t allowed in here")
            assert refused.session()["user"] is None
        stranger.shot("oidc-not-allowed")
        assert stack.app.count("accounts_user") == before
        member.sign_in()
        assert stack.app.count("accounts_user") == before + 1
    finally:
        stack.app.restart()


def test_forged_answers_are_refused(person: NewPerson, stack: Stack) -> None:
    sari = person()
    for query in ("?code=forged&state=forged", "?error=access_denied&state=forged", ""):
        sari.open(f"/auth/callback{query}")
        sari.at("/sign-in?notice=invalid_state")
    sari.sees("expired or was already used")
    forged = {"logout_token": "a.b.c"}
    url = f"{stack.app.url}/auth/backchannel-logout"
    assert requests.post(url, data=forged, timeout=10).status_code == 400


def test_signing_out_of_pocket_id_too(person: NewPerson) -> None:
    sari = person()
    sari.sign_in("/settings")
    sari.shot("oidc-settings")
    sari.button("Sign out of Pocket ID too").click()
    sari.at("/sign-in?notice=signed_out")
    sari.sees("You’re signed out.")
    assert sari.session()["user"] is None
    # Pocket ID asks who is there again.
    sari.leave_for_pocket_id()
    expect(sari.page).to_have_url(re.compile(r"//id\.localhost"))
    expect(sari.button("Continue to Odometrix")).to_have_count(0)
    assert sari.session()["user"] is None


def test_pocket_id_ends_sessions_of_one_person_only(person: NewPerson, stack: Stack) -> None:
    sari, bystander = person(), person()
    sari.sign_in()
    bystander.sign_in()
    elsewhere = person(same=sari)
    elsewhere.enter_pocket_id()
    elsewhere.open()
    elsewhere.leave_for_pocket_id()
    elsewhere.at("/")

    stack.pocket_id.end_sessions(sari.name)
    sari.wait_until_signed_out()
    elsewhere.wait_until_signed_out()
    assert bystander.session()["user"] is not None

    # Disabling the person at Pocket ID ends a session too, and no new one can begin.
    stack.pocket_id.change_person(bystander.name, disabled=True)
    bystander.wait_until_signed_out()


def test_an_administrator_tied_to_a_pocket_id_user(person: NewPerson, stack: Stack) -> None:
    sari = person()
    subject = stack.pocket_id.people[sari.name]
    stack.app.manage("bootstrap_admin", "--username", "keeper", "--oidc-subject", subject)
    sari.sign_in("/settings")
    user = sari.session()["user"]
    assert (user["username"], user["is_administrator"]) == ("keeper", True)
    sari.sees("Installation administrator")
