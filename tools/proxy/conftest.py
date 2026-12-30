"""Reach the rehearsal of tools/rehearse-proxy.sh from each of its places."""

import base64
import hashlib
import os
import subprocess
from collections.abc import Iterator
from pathlib import Path

import pytest
from phone import Phone
from playwright.sync_api import Browser, sync_playwright

NAME = os.environ["COMPOSE_PROJECT_NAME"]
TAILNET, PROXY = os.environ["ODX_TAILNET_ADDRESS"], os.environ["ODX_PROXY_ADDRESS"]
RIG = Path(os.environ["ODX_RIG"])
GATE = f"{TAILNET}:{os.environ['ODX_PORT']}"
GARAGE, CARELESS = "https://garage.odometrix.test", "https://careless.odometrix.test"
Result = subprocess.CompletedProcess[str]


def run(*command: str) -> Result:
    return subprocess.run(command, capture_output=True, text=True, timeout=90)


def docker(*arguments: str) -> str:
    result = run("docker", *arguments)
    assert result.returncode == 0, result.stderr
    return result.stdout.strip()


def on_tailnet(*command: str, as_proxy: bool = False) -> Result:
    """Run a program on another tailnet device, or on the proxy itself."""
    place = [f"--network=container:{NAME}-proxy"]
    if not as_proxy:
        names = ("garage.odometrix.test", "careless.odometrix.test", "id.pocket.test")
        place = [f"--network={NAME}-tailnet", *(f"--add-host={name}:{TAILNET}" for name in names)]
    program, *arguments = command
    options = [f"--volume={RIG}:/rig:ro", "--env=SSL_CERT_FILE=/rig/ca.crt"]
    options += [f"--entrypoint={program}", os.environ["ODX_RIG_IMAGE"]]
    return run("docker", "run", "--rm", *place, *options, *arguments)


def check(*arguments: str, as_proxy: bool = False) -> Result:
    return on_tailnet("python", "/rig/check_deployment.py", *arguments, as_proxy=as_proxy)


def curl(url: str, *options: str) -> tuple[int, str]:
    """Ask from this computer, under the public names. Returns the status and the body."""
    resolve = [f"--connect-to=::{TAILNET}:"] if ".test" in url else []
    result = run(
        "curl",
        "--silent",
        "--max-time=30",
        f"--cacert={RIG}/ca.crt",
        "--write-out=\n%{http_code}",
        *resolve,
        *options,
        url,
    )
    body, _, status = result.stdout.rpartition("\n")
    return int(status), body


@pytest.fixture(scope="session")
def browser() -> Iterator[Browser]:
    pem = run("openssl", "x509", "-in", f"{RIG}/leaf.crt", "-pubkey", "-noout").stdout
    key = base64.b64decode("".join(pem.splitlines()[1:-1]))
    pin = base64.b64encode(hashlib.sha256(key).digest()).decode()
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(
            executable_path=os.environ.get("CHROMIUM_PATH"),
            args=[
                f"--host-resolver-rules=MAP *.test {TAILNET}",
                f"--ignore-certificate-errors-spki-list={pin}",
            ],
        )
        yield browser
        browser.close()


@pytest.fixture
def phone(browser: Browser) -> Iterator[Phone]:
    context = browser.new_context(
        viewport={"width": 393, "height": 852}, is_mobile=True, has_touch=True
    )
    yield Phone(context, context.new_page())
    context.close()
