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
