"""Drive the running Compose installation as an owner on a phone. Run with tools/e2e.sh."""

import os
import re
import subprocess
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit

import pytest
from phone import HOME, ORIGIN, PASSWORD, SIGN_IN, NewPhone, Phone, eventually, said, status
from playwright.sync_api import expect


def garages(phone: Phone) -> Any:
    return phone.context.request.get(f"{ORIGIN}/api/v1/garages/").json()


@pytest.mark.parametrize("theme", ["dark", "light"])
def test_an_owner_signs_in_reloads_and_signs_out(new_phone: NewPhone, theme: str) -> None:
    phone = new_phone(theme)
    page = phone.page
    phone.open("/")
    expect(page).to_have_url(SIGN_IN)
    assert page.evaluate("crossOriginIsolated") is True
    background = page.evaluate("getComputedStyle(document.body).backgroundColor")
    assert background == {"dark": "rgb(22, 22, 22)", "light": "rgb(238, 240, 241)"}[theme]
    assert status(phone, "/api/v1/me/") == 401
    phone.shot(f"sign-in-{theme}")

    phone.sign_in()
    expect(page.get_by_text("No vehicles yet")).to_be_visible()
    assert status(phone, "/api/v1/me/") == 200
    assert page.evaluate("document.cookie") == ""
    expect(page.get_by_text("My garage")).to_be_visible()
    expect(page.get_by_text("IDR")).to_be_visible()
    garage = garages(phone)
    assert garage["personal_garage"]["role"] == "owner"
    assert garage["garages"] == [garage["personal_garage"]]
    phone.shot(f"home-{theme}")

    # Finish the reload's authenticated sync before invalidating its session.
    with page.expect_response(re.compile(r"/changes/(?:\?.*)?$")) as refresh:
        page.reload()
        phone.ready()
    assert refresh.value.status == 200
    expect(page).to_have_url(HOME)
    expect(page.get_by_text("My garage")).to_be_visible()
    assert garages(phone) == garage
    phone.button("Settings").click()
    expect(page.get_by_text("Sari Wulandari")).to_be_visible()
    expect(page.get_by_text("Installation administrator")).to_be_visible()
    phone.shot(f"settings-{theme}")

    phone.button("Sign out").click()
    expect(page).to_have_url(SIGN_IN)
    assert status(phone, "/api/v1/me/") == 401
    assert status(phone, "/api/v1/garages/") == 401
    page.reload()
    phone.ready()
    expect(page).to_have_url(SIGN_IN)

    phone.sign_in()
    expect(page.get_by_text("My garage")).to_be_visible()
    assert garages(phone) == garage


def test_a_wrong_password_is_explained_and_can_be_corrected(new_phone: NewPhone) -> None:
    phone = new_phone()
    phone.refusals_expected = True
    phone.open("/")
    phone.type_credentials("not-the-password")
    phone.page.keyboard.press("Enter")
    expect(said(phone.page, "don’t match")).to_be_visible()
    expect(phone.page).to_have_url(SIGN_IN)
    phone.shot("sign-in-wrong-dark")
    phone.sign_in()


def test_back_does_not_trap_or_reveal(new_phone: NewPhone) -> None:
    phone = new_phone()
    page = phone.page
    page.goto("about:blank")
    phone.open("/")
    phone.sign_in()
    # Sign-in replaced itself, so Back leaves the app rather than bouncing off the form.
    page.go_back()
    assert page.url == "about:blank"

    page.go_forward()
    phone.ready()
    expect(page).to_have_url(HOME)
    phone.sign_out()
    # The entry for Home is still there, but it shows the form and the next Back leaves.
    page.go_back()
    expect(page).to_have_url(SIGN_IN)
    expect(page.get_by_text("No vehicles yet")).to_have_count(0)
    page.go_back()
    assert page.url == "about:blank"


def test_signing_out_in_one_tab_ends_the_other(new_phone: NewPhone) -> None:
    phone = new_phone()
    phone.refusals_expected = True
    phone.open("/")
    phone.sign_in()
    other = phone.context.new_page()
    phone.open("/", other)
    expect(other).to_have_url(HOME)
    phone.page.bring_to_front()
    phone.sign_out()
    # Headless tabs never lose visibility, so deliver the event a real tab switch sends.
    other.evaluate("() => { dispatchEvent(new Event('blur')); dispatchEvent(new Event('focus')); }")
    expect(other).to_have_url(SIGN_IN)
    expect(said(other, "Your session ended")).to_be_visible()


def test_a_chosen_theme_survives_a_reload_from_the_first_paint(new_phone: NewPhone) -> None:
    # Without the service worker, so that stopping Flutter leaves only the loading screen.
    phone = new_phone("dark", service_workers="block")
    phone.open("/")
    phone.button("Light").click()
    body = "getComputedStyle(document.body).backgroundColor"
    eventually(lambda: phone.page.evaluate(body) == "rgb(238, 240, 241)")
    phone.page.route("**/flutter_bootstrap.js*", lambda route: route.abort())
    phone.console.clear()
    phone.page.reload()
    assert phone.page.evaluate(body) == "rgb(238, 240, 241)"
    phone.console.clear()  # The aborted script is this test's own doing.


@pytest.mark.parametrize("missing", ["**/flutter_bootstrap.js*", "**/main.dart.*"])
@pytest.mark.parametrize("renderer", ["", "?renderer=canvaskit"])
def test_a_failed_download_offers_another_try(
    new_phone: NewPhone, missing: str, renderer: str
) -> None:
    phone = new_phone()
    phone.page.route(missing, lambda route: route.abort())
    phone.page.goto(f"{ORIGIN}/{renderer}")
    expect(phone.page.get_by_text("Odometrix didn’t load")).to_be_visible(timeout=20_000)
    phone.page.unroute(missing)
    phone.page.get_by_role("button", name="Try again").click()
    phone.ready()
    expect(phone.page).to_have_url(re.compile(r"/sign-in"))
    phone.console.clear()  # The aborted script is this test's own doing.


@pytest.mark.parametrize("width", [280, 320, 430])
def test_narrow_and_wide_phones(new_phone: NewPhone, width: int) -> None:
    phone = new_phone("light", width)
    phone.open("/")
    phone.shot(f"sign-in-light-{width}")
    phone.sign_in()
    phone.shot(f"home-light-{width}")


def test_canvaskit_path_used_by_safari_and_firefox(new_phone: NewPhone) -> None:
    phone = new_phone()
    phone.open("/?renderer=canvaskit")
    phone.sign_in()
    names = phone.page.evaluate("performance.getEntriesByType('resource').map(r => r.name)")
    assert any("canvaskit.wasm" in name for name in names)
    assert any(re.search(r"main\.dart\.[0-9a-f]+\.js$", name) for name in names)


def test_reduced_motion_signs_in(new_phone: NewPhone) -> None:
    phone = new_phone("dark", reduced_motion="reduce")
    phone.open("/")
    phone.sign_in()


def test_headers_arrive_once_and_hashed_files_are_immutable(new_phone: NewPhone) -> None:
    phone = new_phone()
    phone.open("/")
    names = phone.page.evaluate("performance.getEntriesByType('resource').map(r => r.name)")
    paths = {urlsplit(name).path for name in names if name.startswith(ORIGIN)}
    paths |= {"/", "/sw.js", "/manifest.json"}
    assert any("skwasm.wasm" in path for path in paths)
    for path in paths:
        raw = (
            subprocess.run(
                ["curl", "-s", "-D-", "-o/dev/null", "-H", "Accept-Encoding: br", ORIGIN + path],
                capture_output=True,
                check=True,
            )
            .stdout.decode()
            .lower()
        )
        assert raw.count("cross-origin-opener-policy: same-origin\r\n") == 1, path
        assert raw.count("cross-origin-embedder-policy: require-corp\r\n") == 1, path
        assert raw.count("cross-origin-opener-policy") == 1, path
        assert raw.count("cross-origin-embedder-policy") == 1, path
        hashed = re.search(r"\.[0-9a-f]{8,}\.|/canvaskit-[0-9a-f]{40}/", path)
        assert ("immutable" in raw) is bool(hashed), path
        if not hashed:
            assert re.search(r"cache-control: (no-cache|no-store)\r\n", raw), path
        if path.endswith((".wasm", ".js", ".mjs")) and path != "/boot.js":
            assert "content-encoding: br" in raw, path


def test_the_installation_is_ready_and_its_configuration_is_masked(new_phone: NewPhone) -> None:
    phone = new_phone()
    phone.open("/")
    api = phone.context.request
    ready = api.get(f"{ORIGIN}/api/v1/ready/")
    assert ready.json() == {"status": "ok", "database": "ok", "worker": "ok"}
    config = f"{ORIGIN}/api/v1/operations/config/"
    refused = api.get(config)
    assert (refused.status, refused.json()["code"]) == (401, "not_authenticated")

    phone.sign_in()
    answer = api.get(config)
    assert answer.status == 200
    body = answer.json()
    assert body["database"] == {"host": "db", "port": 5432, "name": "odometrix"}
    assert body["worker"]["status"] == "ok"
    assert body["backup"]["scope"] == "complete"
    # This installation uses local mode and no ntfy, so it has neither credential.
    secrets = {secret["name"]: secret["value"] for secret in body["secrets"]}
    assert secrets.pop("ODX_OIDC_CLIENT_SECRET") == secrets.pop("ODX_NTFY_TOKEN") == ""
    assert set(secrets.values()) == {"********"}
    env = dict(
        line.split("=", 1)
        for line in Path(os.environ["COMPOSE_ENV_FILES"]).read_text().splitlines()
        if "=" in line and not line.startswith("#")
    )
    for name in ("ODX_SECRET_KEY", "ODX_DB_PASSWORD"):
        assert env[name][:8] not in answer.text()


def test_anonymous_writes_need_the_token(new_phone: NewPhone) -> None:
    phone = new_phone()
    api = phone.context.request
    body = {"username": "owner", "password": PASSWORD}
    refused = api.post(f"{ORIGIN}/api/v1/auth/login/", data=body)
    assert (refused.status, refused.json()["code"]) == (403, "csrf_failed")
    assert api.post(f"{ORIGIN}/api/v1/auth/register/", data=body).status == 404
