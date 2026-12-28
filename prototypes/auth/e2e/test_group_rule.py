"""The optional group rule that Odometrix applies itself."""

import re


def test_app_group_restriction_explains_the_refusal(person, stack):
    stack.app.restart(ODX_OIDC_ALLOWED_GROUPS="drivers")
    bob, alice = person(), person()
    bob.use_login_code("bob")
    bob.open()
    bob.begin()
    bob.consent()
    bob.sees("not allowed to use this garage")
    bob.shot("07-denied-by-odometrix")
    assert bob.session()["account"] is None
    alice.use_login_code("alice")
    alice.open()
    alice.begin()
    alice.finish("Alice")
    stack.app.restart()


def test_unticking_groups_at_consent_is_a_refusal(person, stack):
    """Pocket ID v3 lets the person withhold a scope. A missing claim must not grant access."""
    stack.app.restart(ODX_OIDC_ALLOWED_GROUPS="carol-group,drivers")
    carol = person()
    stack.pocket_id.add_person("carol")
    stack.pocket_id.set_group(["alice", "carol"])
    carol.use_login_code("carol")
    carol.open()
    carol.begin()
    carol.page.get_by_role("checkbox", name=re.compile("Groups")).click()
    carol.shot("08-groups-withheld")
    carol.consent()
    carol.sees("not allowed to use this garage")
    assert carol.session()["account"] is None
    stack.app.restart()
