"""What people see while Pocket ID is away."""

from typing import Any

from conftest import NewPerson
from playwright.sync_api import expect
from stack import Stack


def test_an_outage_stays_inside_the_app_and_passes(person: NewPerson, stack: Stack) -> None:
    sari, visitor = person(), person()
    sari.sign_in("/settings")
    halfway = person(same=sari)
    halfway.enter_pocket_id()
    halfway.open()
    callback: dict[str, str] = {}

    def hold(route: Any) -> None:
        # Consent is remembered, so Pocket ID answers with the redirect that carries the code.
        callback["url"] = route.fetch(max_redirects=0).headers["location"]
        # Not an abort: Chromium keeps reloading the error page that would leave behind.
        route.fulfill(body="Held")

    halfway.page.route("**/authorize?**", hold)
    halfway.leave_for_pocket_id()
    expect(halfway.page.get_by_text("Held")).to_be_visible()
    assert callback["url"].startswith(f"{stack.app.url}/auth/callback?")

    stack.pocket_id.stop()
    try:
        halfway.page.goto(callback["url"])
        halfway.at("/sign-in?notice=provider_unavailable")
        halfway.sees("Can’t reach Pocket ID right now")
        # The next sign-in never leaves the app.
        visitor.open()
        visitor.leave_for_pocket_id()
        visitor.sees("Can’t reach Pocket ID right now")
        visitor.at("/sign-in")
        visitor.shot("oidc-outage")
        # Whoever is signed in stays so, even through a restart, and can still sign out here.
        stack.app.restart()
        sari.open("/settings")
        sari.button("Sign out of Pocket ID too").click()
        sari.at("/sign-in?notice=provider_still_signed_in")
        sari.sees("still signed in there")
        assert sari.session()["user"] is None
    finally:
        stack.pocket_id.start()
    # Nothing in the app needs a restart afterwards.
    sari.leave_for_pocket_id()
    sari.at("/")
    assert sari.session()["user"] is not None


def test_an_operator_gets_in_while_pocket_id_is_down(person: NewPerson, stack: Stack) -> None:
    rescue, stranger = person(), person()
    stack.pocket_id.stop()
    try:
        output = stack.app.manage("recover_admin", "--temporary", "rescue", "--hours", "1")
        link = output.strip().splitlines()[-1]
        assert link.startswith(f"{stack.app.url}/auth/recovery?token=")
        path = link.removeprefix(stack.app.url)
        # A preview opens the link first, which uses nothing up.
        assert rescue.context.request.get(link).ok
        rescue.open(path)
        rescue.sees("Recover access")
        rescue.shot("recovery")
        assert rescue.session()["user"] is None
        rescue.button("Use recovery link").click()
        rescue.at("/")
        session = rescue.session()
        assert session["user"]["is_administrator"] is True
        assert (session["auth_mode"], session["session_method"]) == ("oidc", "recovery")

        # The same link again, and the ordinary screen, let nobody in.
        stranger.open(path)
        stranger.button("Use recovery link").click()
        stranger.sees("expired or was already used")
        stranger.button("Go to sign in").click()
        stranger.at("/sign-in")
        expect(stranger.page.get_by_role("textbox")).to_have_count(0)
        assert stranger.session()["user"] is None

        # The operator can end it before its time.
        stack.app.manage("revoke_sessions", "--username", "rescue")
        assert rescue.session()["user"] is None
    finally:
        stack.pocket_id.start()
