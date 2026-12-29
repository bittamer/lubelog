"""The administration when Pocket ID is the only way in, and new accounts are closed."""

import re

from conftest import NewPerson, Person
from playwright.sync_api import expect
from stack import Stack

USERS, SETTINGS = "/admin/accounts/user/", "/admin/operations/installationsettings/1/change/"


def test_an_administrator_enters_confirms_and_closes_new_accounts(
    person: NewPerson, stack: Stack
) -> None:
    keeper, member, stranger = person(), person(), person()
    url = stack.app.url
    keeper.enter_pocket_id()
    keeper.add_passkey()

    # From the administration through the app and Pocket ID, and back.
    keeper.page.goto(url + USERS)
    keeper.at("/sign-in?next=%2Fadmin%2Faccounts%2Fuser%2F")
    keeper.leave_for_pocket_id()
    keeper.consent()
    expect(keeper.page).to_have_url(re.compile(r"/admin/"))
    expect(keeper.page.get_by_text("is not an administrator")).to_be_visible()
    # Other tests share this installation, and bootstrap_admin works only while it has nobody.
    role = "UPDATE accounts_user SET is_superuser = {0}, is_staff = {0} WHERE username = %s"
    stack.app.execute(role.format("true"), keeper.name)
    try:
        keeper.page.goto(url + USERS)
        expect(keeper.page.get_by_role("link", name=keeper.name)).to_be_visible()
        administer(keeper, member, stranger, stack)
    finally:
        stack.app.execute(role.format("false"), keeper.name)
        stack.app.execute("DELETE FROM operations_installationsettings WHERE id = %s", "1")


def administer(keeper: Person, member: Person, stranger: Person, stack: Stack) -> None:
    url = stack.app.url
    # Changing one's mind at Pocket ID opens no form. The passkey does.
    keeper.recall_proof()
    keeper.page.goto(url + SETTINGS)
    confirm = keeper.page.get_by_role("link", name="Confirm with Pocket ID")
    expect(keeper.page.locator("input[type=password]")).to_have_count(0)
    keeper.shot("oidc-admin-confirm")
    confirm.click()
    expect(keeper.page).to_have_url(re.compile(r"//id\.localhost"))
    keeper.page.get_by_text("Cancel", exact=True).click()
    expect(keeper.page.get_by_text("You didn’t confirm")).to_be_visible()
    confirm.click()
    keeper.button("Continue with passkey").click()
    expect(keeper.page).to_have_url(url + SETTINGS)
    keeper.page.get_by_label("New accounts").select_option("closed")
    keeper.button("Save").click()
    expect(keeper.page.get_by_text("Only accounts an administrator creates")).to_be_visible()

    # Whoever the administrator adds gets in. Nobody else does.
    keeper.page.goto(f"{url}{USERS}add/")
    keeper.page.get_by_label("Username").fill(member.name)
    keeper.page.get_by_label("User ID at Pocket ID").fill(stack.pocket_id.people[member.name])
    keeper.button("Save").click()
    expect(keeper.page.get_by_text("was added successfully")).to_be_visible()
    accounts = stack.app.count("accounts_user")
    member.sign_in()
    assert member.session()["user"]["username"] == member.name
    stranger.enter_pocket_id()
    stranger.open()
    stranger.leave_for_pocket_id()
    stranger.consent()
    stranger.at("/sign-in?notice=registration_closed")
    stranger.sees("New accounts are closed here")
    assert stack.app.count("accounts_user") == accounts
