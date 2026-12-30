#!/usr/bin/env python3
"""Check a deployment behind the reverse proxy. Reads only, and names no address in its output.

    tools/check_deployment.py server                       on the application host
    tools/check_deployment.py public https://GARAGE        from anywhere
    tools/check_deployment.py direct TAILNET-ADDRESS:PORT  from any device but the proxy

Exits with 1 if any check fails. See docs/reverse-proxy.md.
"""

import argparse
import http.client
import ipaddress
import json
import socket
import ssl
import subprocess
import sys
from email.message import Message
from http.cookies import SimpleCookie
from typing import Any
from urllib.parse import urlsplit

TIMEOUT = 10
Answer = tuple[int, Message, bytes]
# Django sends each of these. A second copy from the proxy breaks offline storage.
ONCE = {
    "Cross-Origin-Opener-Policy": "same-origin",
    "Cross-Origin-Embedder-Policy": "require-corp",
    "Cross-Origin-Resource-Policy": "same-origin",
    "X-Frame-Options": "DENY",
}
FORGED = {
    "Forwarded": "for=127.0.0.1;host=forged.example;proto=https",
    "X-Forwarded-For": "127.0.0.1",
    "X-Forwarded-Host": "forged.example",
    "X-Forwarded-Proto": "https",
    "X-Real-IP": "127.0.0.1",
}


class Report:
    def __init__(self) -> None:
        self.failed = False

    def check(self, passed: bool, claim: str, hint: str = "") -> None:
        print(f"ok    {claim}" if passed else f"FAIL  {claim}{hint and f'. {hint}'}")
        self.failed |= not passed


def ask(
    scheme: str,
    host: str,
    port: int,
    path: str,
    method: str = "GET",
    headers: dict[str, str] | None = None,
) -> Answer:
    """One request that follows no redirect and uses no proxy settings."""
    connection = (
        http.client.HTTPSConnection(
            host, port, timeout=TIMEOUT, context=ssl.create_default_context()
        )
        if scheme == "https"
        else http.client.HTTPConnection(host, port, timeout=TIMEOUT)
    )
    try:
        connection.request(method, path, headers=headers or {})
        response = connection.getresponse()
        return response.status, response.headers, response.read()
    finally:
        connection.close()


def check_public(report: Report, origin: str) -> None:
    parts = urlsplit(origin)
    if parts.scheme != "https" or not parts.hostname or origin.rstrip("/").count("/") != 2:
        sys.exit("Give the public origin, like https://garage.example.com.")
    host, port = parts.hostname, parts.port or 443

    def get(path: str, method: str = "GET", **headers: str) -> Answer:
        named = {name.replace("_", "-"): value for name, value in headers.items()}
        return ask("https", host, port, path, method, named)

    try:
        status, headers, _ = get("/")
    except ssl.SSLError:
        return report.check(False, "The certificate is trusted")
    except (OSError, http.client.HTTPException) as error:
        return report.check(False, "The public address answers", type(error).__name__)
    report.check(True, "The certificate is trusted")
    hint = "502 means the proxy cannot reach the gate, 403 that the gate does not know the proxy"
    report.check(status == 200, "The app opens", f"HTTP {status}. {hint}")
    for name, value in ONCE.items():
        report.check(headers.get_all(name) == [value], f"{name} arrives once")
    report.check(
        len(headers.get_all("Content-Security-Policy") or []) == 1,
        "Content-Security-Policy arrives once",
    )
    report.check(
        len(headers.get_all("Strict-Transport-Security") or []) == 1,
        "Strict-Transport-Security arrives once",
        "Turn on HSTS at the proxy, only there",
    )

    try:
        status, headers, _ = ask("http", host, 80, "/sign-in")
        moved = status in {301, 308} and headers["Location"].startswith(f"https://{host}")
        report.check(moved, "Plain HTTP moves to HTTPS", "Turn on Force SSL")
    except (OSError, http.client.HTTPException):
        report.check(True, "Plain HTTP is closed")

    _, headers, _ = get("/sw.js")
    report.check(
        headers.get_all("Cache-Control") == ["no-cache"],
        "The proxy leaves caching to the app",
        "Turn off Cache Assets",
    )
    for path, claim in (
        ("health/", "Web and PostgreSQL are healthy"),
        ("ready/", "The installation is ready, worker included"),
    ):
        status, _, _ = get(f"/api/v1/{path}")
        report.check(status == 200, claim, f"HTTP {status}")

    status, headers, body = get("/api/v1/auth/session/", **FORGED)
    try:
        session = json.loads(body)
    except ValueError:
        session = {}
    report.check(
        status == 200 and "csrf_token" in session and headers["Cache-Control"] == "no-store",
        "The API answers at the same origin",
    )
    cookie = SimpleCookie(headers["Set-Cookie"] or "").get("__Host-odx_csrf")
    report.check(
        cookie is not None
        and bool(cookie["secure"] and cookie["httponly"])
        and (cookie["path"], cookie["domain"], cookie["samesite"]) == ("/", "", "Lax"),
        "Cookies are Secure, HttpOnly and bound to this host",
        "ODX_PUBLIC_ORIGIN must be the https address",
    )
    if cookie is not None and session:

        def sign_out(sender: str) -> int:
            # Nobody is signed in here, so this changes nothing.
            named = {
                "X-CSRFToken": session["csrf_token"],
                "Origin": sender,
                "Referer": f"{sender}/",
            }
            named |= {
                "Cookie": f"__Host-odx_csrf={cookie.value}",
                "Content-Type": "application/json",
            }
            return ask("https", host, port, "/api/v1/auth/logout/", "POST", named)[0]

        hint = "ODX_PUBLIC_ORIGIN differs from the address people open"
        report.check(sign_out(origin.rstrip("/")) == 200, "A form from this origin counts", hint)
        report.check(sign_out("https://forged.example") == 403, "One from elsewhere is refused")
    status, _, _ = get("/api/v1/operations/config/")
    report.check(status == 401, "Private endpoints need a session")

    status, headers, _ = get("/auth/callback?code=forged&state=forged", **FORGED)
    report.check(
        status == 302 and headers["Location"] == "/sign-in?notice=invalid_state",
        "The sign-in callback reaches Django, which refuses a forged answer",
        f"HTTP {status}",
    )


def check_direct(report: Report, target: str) -> None:
    host, _, port = target.rpartition(":")
    if not host or not port.isdecimal():
        sys.exit("Give the application host's tailnet address and port, like 100.64.0.10:8080.")
    for claim, headers in (("", {}), (" with forged headers", FORGED)):
        try:
            status, _, _ = ask("http", host, int(port), "/api/v1/live/", headers=headers)
        except (OSError, http.client.HTTPException):
            report.check(True, f"No connection from here{claim}")
        else:
            report.check(status == 403, f"Refused from here{claim}", f"HTTP {status}")
    for closed, name in ((5432, "PostgreSQL"), (8000, "Web")):
        try:
            socket.create_connection((host, closed), timeout=3).close()
        except OSError:
            report.check(True, f"{name} has no open port {closed}")
        else:
            report.check(False, f"{name} has no open port {closed}")


def compose(*arguments: str) -> str:
    command = ["docker", "compose", *arguments]
    return subprocess.run(command, check=True, capture_output=True, text=True).stdout


def check_server(report: Report) -> None:
    containers: dict[str, Any] = {}
    for service in ("web", "worker", "db", "gate"):
        try:
            identifier = compose("ps", "--quiet", service).split()
            command = ["docker", "inspect", *identifier]
            found = subprocess.run(command, check=True, capture_output=True, text=True).stdout
        except (subprocess.CalledProcessError, FileNotFoundError):
            found = "[]"
        described = json.loads(found or "[]")
        health = described[0]["State"].get("Health", {}).get("Status") if described else "missing"
        report.check(health == "healthy", f"{service} is healthy", str(health))
        if described:
            containers[service] = described[0]
    if len(containers) < 4:
        return report.check(False, "All four services run", "Is deploy/gate.yaml in COMPOSE_FILE?")

    def published(service: str) -> list[str]:
        bindings = containers[service]["HostConfig"]["PortBindings"] or {}
        return [entry["HostIp"] for entries in bindings.values() for entry in entries]

    report.check(published("web") == ["127.0.0.1"], "Web listens on this computer only")
    for service, name in (("db", "PostgreSQL"), ("worker", "The worker")):
        report.check(published(service) == [], f"{name} publishes no port")
    networks = list(containers["db"]["NetworkSettings"]["Networks"])
    inspect = ["docker", "network", "inspect", "--format", "{{.Internal}}", *networks]
    internal = subprocess.run(inspect, check=True, capture_output=True, text=True).stdout
    report.check(internal.split() == ["true"], "PostgreSQL joins only the private network")

    gate = dict(entry.split("=", 1) for entry in containers["gate"]["Config"]["Env"])
    web = dict(entry.split("=", 1) for entry in containers["web"]["Config"]["Env"])
    for name in ("ODX_TAILNET_ADDRESS", "ODX_PROXY_ADDRESS"):
        try:
            address = ipaddress.ip_address(gate[name])
            private = not (address.is_global or address.is_unspecified or address.is_loopback)
        except ValueError:
            private = False
        report.check(private, f"{name} is one private address")
    origin = web["ODX_PUBLIC_ORIGIN"]
    report.check(origin.startswith("https://"), "ODX_PUBLIC_ORIGIN uses HTTPS")
    try:
        named = {"Host": urlsplit(origin).netloc}
        status, _, _ = ask(
            "http", "127.0.0.1", int(gate["ODX_PORT"]), "/api/v1/ready/", "GET", named
        )
    except (OSError, http.client.HTTPException):
        status = 0
    report.check(status == 200, "The installation is ready", f"HTTP {status}")


def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("view", choices=("server", "public", "direct"))
    parser.add_argument("target", nargs="?", default="")
    arguments = parser.parse_args()
    if bool(arguments.target) == (arguments.view == "server"):
        parser.error("public and direct need an address, server needs none")
    report = Report()
    match arguments.view:
        case "server":
            check_server(report)
        case "public":
            check_public(report, arguments.target)
        case "direct":
            check_direct(report, arguments.target)
    sys.exit(report.failed)


if __name__ == "__main__":
    main()
