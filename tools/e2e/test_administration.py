"""The restricted administration in the running installation, with an operator and an owner."""

import re
from collections.abc import Callable
from typing import Any
from uuid import uuid4

from phone import ORIGIN, PASSWORD, NewPhone, Phone, make_proof_old, status
from playwright.sync_api import expect

NewOwner = Callable[..., Phone]
USERS, SETTINGS = "/admin/accounts/user/", "/admin/operations/installationsettings/1/change/"


def at(phone: Phone, path: str) -> None:
    expect(phone.page).to_have_url(re.compile(re.escape(ORIGIN + path) + r"$"))


def heading(phone: Phone, text: str) -> None:
    expect(phone.page.get_by_role("heading", name=text, exact=True)).to_be_visible()


def fits(phone: Phone) -> None:
    """The page itself never scrolls sideways. A wide table does so in its own frame."""
    assert phone.page.evaluate("document.documentElement.scrollWidth <= innerWidth")


def keep_something_private(owner: Phone) -> tuple[str, str]:
    """Add a vehicle as its owner. Return its name and its address in the API."""
    api = owner.context.request
    token = api.get(f"{ORIGIN}/api/v1/auth/session/").json()["csrf_token"]
    garage = api.get(f"{ORIGIN}/api/v1/garages/").json()["personal_garage"]["id"]
    name = f"Rahasia-{uuid4().hex[:8]}"
    vehicle: dict[str, Any] = {
        "name": name,
        "vehicle_class": "car",
        "powertrain": "combustion",
        "submission_id": str(uuid4()),
    }
    vehicles = f"{ORIGIN}/api/v1/garages/{garage}/vehicles/"
    created = api.post(vehicles, data=vehicle, headers={"X-CSRFToken": token})
    assert created.status == 201
    return name, f"/api/v1/garages/{garage}/vehicles/{created.json()['id']}/"


def test_an_operator_runs_the_installation_without_seeing_a_garage(
    new_owner: NewOwner, new_phone: NewPhone
) -> None:
    rider = new_owner()
    rider.refusals_expected = True
    name, vehicle = keep_something_private(rider)
    assert status(rider, vehicle) == 200

    # From the administration to the app's own sign-in and back.
    keeper = new_phone("dark")
    page = keeper.page
    page.goto(ORIGIN + USERS)
    at(keeper, "/sign-in?next=%2Fadmin%2Faccounts%2Fuser%2F")
    keeper.ready()
    keeper.type_credentials()
    page.keyboard.press("Enter")
    at(keeper, USERS)
    heading(keeper, "Users")

    # A second administrator, for the rest of this test.
    second = new_phone("light")
    second.username = f"keeper-{uuid4().hex[:8]}"
    page.get_by_role("link", name="Add user").click()
    page.get_by_label("Username").fill(second.username)
    page.get_by_label("Starting password").fill(PASSWORD)
    page.get_by_label("Password again").fill(PASSWORD)
    page.get_by_label("Administrator").check()
    fits(keeper)
    keeper.shot("admin-add-user-dark")
    page.get_by_role("button", name="Save", exact=True).click()
    expect(page.get_by_text("was added successfully")).to_be_visible()

    # In the app the service worker is in charge. It leaves these pages to Django.
    second.open("/")
    second.sign_in()
    page = second.page
    page.reload()
    second.ready()
    page.wait_for_function("navigator.serviceWorker.controller !== null")
    second.button("Settings").click()
    second.page.get_by_role("button", name=re.compile("^Administration")).click()
    at(second, "/admin/")
    heading(second, "Overview")
    expect(page.get_by_text("Running, last seen")).to_be_visible()
    expect(page.get_by_text("********")).to_have_count(2)
    fits(second)
    second.shot("admin-overview-light")

    # Nothing the rider keeps is here, by search or by address.
    page.goto(f"{ORIGIN}{USERS}?q={name}")
    expect(page.get_by_text("0 users", exact=False).first).to_be_visible()
    page.goto(f"{ORIGIN}{USERS}?q={rider.username}")
    expect(page.get_by_role("link", name=rider.username)).to_be_visible()
    second.shot("admin-users-light")
    for path in (vehicle, f"{vehicle}photo/", vehicle.split("vehicles/")[0]):
        assert status(second, path) == 404
    for path in ("/admin/garages/garage/", "/admin/vehicles/vehicle/", "/admin/records/record/"):
        assert status(second, path) == 404

    # An old proof is not enough to change anything.
    make_proof_old(second.username)
    page.goto(ORIGIN + SETTINGS)
    heading(second, "Confirm it’s you")
    fits(second)
    second.shot("admin-confirm-light")
    page.get_by_label("Password").fill(PASSWORD)
    page.get_by_role("button", name="Continue").click()
    at(second, SETTINGS)
    page.get_by_label("Days of offline access").fill("21")
    fits(second)
    second.shot("admin-settings-light")
    page.get_by_role("button", name="Save", exact=True).click()
    at(second, "/admin/")
    expect(page.get_by_text("21 days", exact=True)).to_be_visible()
    public = rider.context.request.get(f"{ORIGIN}/api/v1/installation/").json()
    assert public["offline_days"] == 21

    # An owner has no business here, and one who is turned off is signed out at once.
    refused = rider.page.goto(f"{ORIGIN}/admin/")
    assert refused is not None and refused.status == 403
    expect(rider.page.get_by_text("is not an administrator")).to_be_visible()
    page.goto(f"{ORIGIN}{USERS}?q={rider.username}")
    page.get_by_role("link", name=rider.username).click()
    fits(second)
    second.shot("admin-user-light")
    page.get_by_label("Active").uncheck()
    page.get_by_role("button", name="Save", exact=True).click()
    expect(page.get_by_text("was changed successfully")).to_be_visible()
    assert status(rider, "/api/v1/me/") == 401


def test_the_administration_in_the_dark(new_phone: NewPhone) -> None:
    for width in (393, 1280):
        phone = new_phone("dark", width=width)
        phone.open("/")
        phone.sign_in()
        for name, path in {
            "overview": "/admin/",
            "users": USERS,
            "settings": SETTINGS,
        }.items():
            phone.page.goto(ORIGIN + path)
            expect(phone.page.get_by_role("link", name="Back to Odometrix")).to_be_visible()
            fits(phone)
            phone.shot(f"admin-{name}-dark-{width}")
