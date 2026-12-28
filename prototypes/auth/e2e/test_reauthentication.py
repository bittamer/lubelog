"""Recent authentication for a sensitive action, confirmed with a real passkey ceremony."""

from conftest import enroll_passkey


def test_sensitive_action_asks_for_the_passkey_again(person, stack):
    stack.app.restart(ODX_RECENT_AUTH_SECONDS="8")
    dana, other = person(), person()
    stack.pocket_id.add_person("dana")
    enroll_passkey(dana, "dana")
    dana.open()
    dana.begin()
    dana.finish("Dana")
    other.sign_in("dana")
    before = dana.session()["session"]["auth_time"]
    dana.page.wait_for_timeout(9_000)
    dana.button("Sign out other devices").click()
    dana.sees("Confirm it is you")
    dana.button("Confirm with Pocket ID").click()
    dana.button("Continue with passkey").click()
    dana.sees("Signed in as Dana Example")
    assert dana.session()["session"]["auth_time"] > before
    dana.button("Sign out other devices").click()
    dana.sees("Other devices are signed out.")
    assert other.session()["account"] is None
