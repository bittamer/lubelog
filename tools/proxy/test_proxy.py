"""One origin behind the proxy, and no other way in. Run with tools/rehearse-proxy.sh."""

import re
import subprocess
from pathlib import Path
from typing import Any

import pytest
from conftest import CARELESS, GARAGE, GATE, NAME, PROXY, TAILNET, check, curl, docker, on_tailnet
from phone import Phone, compose, eventually, said
from playwright.sync_api import expect

FORGED = [
    f"--header={header}"
    for header in (
        f"X-Forwarded-For: {PROXY}",
        f"X-Real-IP: {PROXY}",
        f"Forwarded: for={PROXY};proto=https",
        "X-Forwarded-Proto: https",
        "X-Forwarded-Host: forged.example",
    )
]
# Tries every address at once and prints those that let it connect.
OPEN_PORTS = """
import socket, sys
from concurrent.futures import ThreadPoolExecutor

def connects(target):
    host, port = target.split(":")
    try:
        socket.create_connection((host, int(port)), 3).close()
    except OSError:
        return False
    return True

targets = sys.argv[1:]
with ThreadPoolExecutor(len(targets)) as pool:
    print(*(target for target, open_ in zip(targets, pool.map(connects, targets)) if open_))
"""
CHECK = Path(__file__).parents[1] / "check_deployment.py"


def session(phone: Phone) -> Any:
    # In the page, because the test's own client knows neither the name nor the certificate.
    return phone.page.evaluate("fetch('/api/v1/auth/session/').then((answer) => answer.json())")


def sign_in(phone: Phone, path: str = "/") -> None:
    phone.open(path)
    phone.button("Sign in with Pocket ID").click()
    expect(phone.page).to_have_url(GARAGE + path)
    phone.ready()


def test_the_checks_pass_from_every_side() -> None:
    server = subprocess.run([CHECK, "server"], capture_output=True, text=True)
    for result in (server, check("public", GARAGE), check("direct", GATE)):
        assert result.returncode == 0, result.stdout + result.stderr
        # Whoever runs the checks may show what they print.
        assert not re.search(r"odometrix\.test|\d+\.\d+\.\d+\.\d+", result.stdout)


def test_the_checks_notice_a_careless_proxy_and_an_open_way_in() -> None:
    result = check("public", CARELESS)
    assert result.returncode == 1
    for claim in (
        "Cross-Origin-Opener-Policy arrives once",
        "Strict-Transport-Security arrives once",
        "Plain HTTP moves to HTTPS",
        "The proxy leaves caching to the app",
        "A form from this origin counts",
    ):
        assert f"FAIL  {claim}" in result.stdout
    # The proxy's own place is the one from which the gate must open, so it is not "direct".
    result = check("direct", GATE, as_proxy=True)
    assert result.returncode == 1
    assert "FAIL  Refused from here with forged headers" in result.stdout


def test_only_the_proxys_connection_counts_and_not_what_a_header_says() -> None:
    url = f"http://{GATE}/api/v1/live/"
    host = "--header=Host: garage.odometrix.test"
    ask = ("curl", "--silent", "--output", "/dev/null", "--write-out", "%{http_code}", "-m", "5")

    def status(*options: str, trusted: bool = False) -> str:
        # The proxy's image has curl. A stranger borrows it on a separate address.
        place = f"container:{NAME}-proxy" if trusted else f"{NAME}-tailnet"
        run = ("run", "--rm", f"--network={place}", "nginx:1.29-alpine")
        return docker(*run, *ask, *options, url)

    assert status(host, *FORGED) == "403"
    assert status(host, *FORGED, trusted=True) == "200"
    # A proxy that forgot HTTPS, or asks for another name, gets nothing either.
    assert status(host, trusted=True) == "421"
    assert status("--header=Host: forged.example", *FORGED, trusted=True) == "400"
    # Neither does this computer through its tailnet address.
    assert curl(url)[0] == 403
    assert curl(CARELESS.replace("https", "http") + "/api/v1/live/")[0] == 421


def test_web_and_postgresql_cannot_be_reached_around_the_gate() -> None:
    template = "{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}"
    ways = []
    for service, port in (("db", "5432"), ("web", "8000")):
        container = compose("ps", "--quiet", service).strip()
        addresses = [*docker("inspect", "--format", template, container).split(), TAILNET]
        ways += [f"{address}:{port}" for address in addresses]
    assert len(ways) == 5
    # The gate goes along, so that a probe that reaches nothing at all would show.
    result = on_tailnet("python", "-c", OPEN_PORTS, GATE, *ways)
    assert result.stdout.split() == [GATE], result.stderr


def test_forged_forwarding_through_the_proxy_changes_no_address(tmp_path: Path) -> None:
    jar = f"--cookie-jar={tmp_path / 'jar'}"
    status, body = curl(f"{GARAGE}/api/v1/auth/session/", jar, *FORGED)
    token = re.search(r'"csrf_token":"([^"]+)"', body)
    assert status == 200 and token
    begin = [
        f"--cookie={tmp_path / 'jar'}",
        f"--header=X-CSRFToken: {token[1]}",
        f"--referer={GARAGE}/",
        "--json",
        '{"return_to": "//forged.example/"}',
    ]
    url = f"{GARAGE}/api/v1/auth/oidc/login/"
    status, body = curl(url, *begin, f"--header=Origin: {GARAGE}", *FORGED)
    assert status == 200, body
    assert "redirect_uri=https%3A%2F%2Fgarage.odometrix.test%2Fauth%2Fcallback" in body
    assert "forged" not in body
    assert curl(url, *begin, "--header=Origin: https://forged.example", *FORGED)[0] == 403


def test_bodies_up_to_the_upload_limit_reach_django(phone: Phone) -> None:
    sign_in(phone)
    # An anonymous request can be refused before its body arrives. Send a full-size file
    # and check that the application's photo validator actually receives it.
    result = phone.page.evaluate(
        """async token => {
          const headers = {'X-CSRFToken': token};
          const garage = (await (await fetch('/api/v1/garages/')).json()).personal_garage;
          const vehicles = '/api/v1/garages/' + garage.id + '/vehicles/';
          const created = await fetch(vehicles, {
            method: 'POST', headers: {...headers, 'Content-Type': 'application/json'},
            body: JSON.stringify({name: 'Test', vehicle_class: 'car', powertrain: 'combustion'})
          });
          if (!created.ok) return [created.status, 'vehicle creation failed'];
          const body = new FormData();
          body.append('photo', new Blob([new Uint8Array(15 * 1024 * 1024)],
                      {type: 'image/jpeg'}), 'test.jpg');
          const response = await fetch(vehicles + (await created.json()).id + '/photo/',
                                       {method: 'PUT', headers, body});
          return [response.status, (await response.json()).code];
        }""",
        session(phone)["csrf_token"],
    )
    assert result == [400, "invalid_photo"]


def test_provider_sign_in_over_https_and_sign_out_from_its_side(phone: Phone) -> None:
    sign_in(phone, "/settings")
    assert session(phone)["session_method"] == "oidc"
    # The provider lives on another site, so this also shows that Lax cookies survive the return.
    cookies = {cookie["name"]: cookie for cookie in phone.context.cookies(GARAGE)}
    cookie = cookies["__Host-odx_session"]
    assert (cookie["secure"], cookie["httpOnly"], cookie["sameSite"]) == (True, True, "Lax")
    assert (cookie["domain"], cookie["path"]) == ("garage.odometrix.test", "/")
    assert phone.page.evaluate("[document.cookie, isSecureContext, crossOriginIsolated]") == [
        "",
        True,
        True,
    ]
    phone.page.wait_for_function("navigator.serviceWorker.ready")

    # A restart of the whole path keeps the person signed in.
    compose("restart", "web", "gate")
    compose("up", "--detach", "--wait")
    phone.open("/settings")
    assert session(phone)["user"]["username"] == "sari"

    status, body = curl("https://id.pocket.test/end-sessions", "--data=")
    assert (status, body) == (200, '{"status": 200}')
    assert session(phone)["user"] is None


def test_health_follows_the_database_and_comes_back() -> None:
    def statuses() -> list[int]:
        return [curl(f"{GARAGE}/api/v1/{path}/")[0] for path in ("live", "health", "ready")]

    assert statuses() == [200, 200, 200]
    compose("stop", "db")
    try:
        assert statuses() == [200, 503, 503]
        assert check("public", GARAGE).returncode == 1
    finally:
        compose("start", "db")
    eventually(lambda: statuses() == [200, 200, 200], 60)


def test_without_the_gate_nothing_answers_for_the_app() -> None:
    compose("stop", "gate")
    try:
        assert curl(f"{GARAGE}/api/v1/live/")[0] == 502
        assert "FAIL  The app opens" in check("public", GARAGE).stdout
    finally:
        compose("up", "--detach", "--wait")
    assert curl(f"{GARAGE}/api/v1/live/")[0] == 200


def test_an_operator_recovers_access_while_the_provider_is_down(phone: Phone) -> None:
    docker("stop", "--time=1", f"{NAME}-provider")
    try:
        phone.open("/")
        phone.button("Sign in with Pocket ID").click()
        expect(said(phone.page, "Can’t reach Pocket ID right now").first).to_be_visible()
        command = ["recover_admin", "--temporary", "rescue", "--hours", "1"]
        output = compose("exec", "-T", "web", "python", "manage.py", *command)
        link = output.split()[-1]
        assert link.startswith(f"{GARAGE}/auth/recovery?token=")
        phone.open(link.removeprefix(GARAGE))
        phone.button("Use recovery link").click()
        expect(phone.page).to_have_url(f"{GARAGE}/")
        assert session(phone)["user"]["is_administrator"] is True
        # The gate's log names the page and keeps the token out.
        log = compose("logs", "gate")
        assert "path=/auth/recovery" in log
        assert link.split("token=")[1] not in log
    finally:
        docker("start", f"{NAME}-provider")


def test_the_server_check_refuses_a_wide_or_public_proxy_address(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    try:
        for address in ("8.8.8.8", "100.64.0.0/10", "0.0.0.0/0"):
            with monkeypatch.context() as changed:
                changed.setenv("ODX_PROXY_ADDRESS", address)
                compose("up", "--detach", "--wait")
                assert curl(f"http://{GATE}/api/v1/live/", *FORGED)[0] == 403
                result = subprocess.run([CHECK, "server"], capture_output=True, text=True)
            assert result.returncode == 1
            assert "FAIL  ODX_PROXY_ADDRESS is one private address" in result.stdout
    finally:
        compose("up", "--detach", "--wait")
