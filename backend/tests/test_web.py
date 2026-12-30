import io
import os
import subprocess
import sys
from pathlib import Path
from typing import Any

import pytest
import yaml
from django.core.management import call_command
from django.db import DatabaseError
from django.test import Client

BACKEND = Path(__file__).resolve().parent.parent
ENGINE = "a" * 40
SINGLE_HEADERS = {
    "Cross-Origin-Opener-Policy": "same-origin",
    "Cross-Origin-Embedder-Policy": "require-corp",
    "Cross-Origin-Resource-Policy": "same-origin",
    "X-Content-Type-Options": "nosniff",
}


@pytest.fixture
def web(tmp_path: Path, settings: Any) -> Client:
    files = {
        "index.html": "<title>shell</title>",
        "flutter_bootstrap.js": "boot",
        "manifest.json": "{}",
        "sw.js": "worker",
        "main.dart.0123456789abcdef.js": "app",
        f"canvaskit-{ENGINE}/skwasm.wasm": "wasm",
        "pdfjs-6.5.438/pdf.js": "export {}",
    }
    for name, content in files.items():
        (tmp_path / name).parent.mkdir(exist_ok=True)
        (tmp_path / name).write_text(content)
    settings.WEB_ROOT = settings.WHITENOISE_ROOT = tmp_path
    return Client()


@pytest.mark.parametrize(
    ("path", "cache"),
    [
        ("/", "no-cache"),
        ("/sign-in", "no-cache"),
        ("/flutter_bootstrap.js", "no-cache"),
        ("/manifest.json", "no-cache"),
        ("/sw.js", "no-cache"),
        ("/main.dart.0123456789abcdef.js", "max-age=315360000, public, immutable"),
        (f"/canvaskit-{ENGINE}/skwasm.wasm", "max-age=315360000, public, immutable"),
        ("/pdfjs-6.5.438/pdf.js", "max-age=315360000, public, immutable"),
    ],
)
def test_client_files_are_isolated_and_cached_by_name(web: Client, path: str, cache: str) -> None:
    response = web.get(path)
    assert response.status_code == 200
    assert response["Cache-Control"] == cache
    assert "default-src 'self'" in response["Content-Security-Policy"]
    assert "Access-Control-Allow-Origin" not in response
    for name, value in SINGLE_HEADERS.items():
        assert [v for k, v in response.items() if k.lower() == name.lower()] == [value]


def test_client_routes_get_the_shell_and_missing_files_do_not(web: Client) -> None:
    assert b"shell" in web.get("/vehicles/anything").content
    for path in ("/main.dart.js", "/assets/gone.png"):
        assert web.get(path).status_code == 404
    assert web.post("/").status_code == 405
    # A mistyped sign-in address must not look like the app.
    assert web.get("/auth/nothing").status_code == 404


def test_unknown_api_paths_answer_in_json(web: Client) -> None:
    response = web.get("/api/v1/nothing/")
    assert response.status_code == 404
    assert response.json()["code"] == "not_found"
    assert response["Cache-Control"] == "no-store"
    assert response["Cross-Origin-Opener-Policy"] == "same-origin"


def test_another_host_name_is_refused(web: Client) -> None:
    assert (
        web.get("/api/v1/auth/session/", headers={"Host": "elsewhere.example"}).status_code == 400
    )


def test_forwarded_headers_neither_open_a_host_nor_turn_on_https(web: Client) -> None:
    forged = {"X-Forwarded-Host": "localhost", "X-Forwarded-Proto": "https"}
    assert web.get("/", headers={"Host": "elsewhere.example", **forged}).status_code == 400
    request = web.get("/", headers=forged | {"X-Forwarded-For": "203.0.113.9"}).wsgi_request
    assert (request.is_secure(), request.get_host()) == (False, "testserver")
    assert request.META["REMOTE_ADDR"] == "127.0.0.1"


@pytest.mark.django_db
def test_health_reports_the_database(web: Client, monkeypatch: pytest.MonkeyPatch) -> None:
    assert web.get("/api/v1/health/").json() == {"status": "ok"}

    def fail() -> None:
        raise DatabaseError("down")

    monkeypatch.setattr("config.health.connection.cursor", fail)
    response = web.get("/api/v1/health/")
    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}


@pytest.mark.django_db
def test_migrations_match_the_models() -> None:
    call_command("makemigrations", "--check", "--dry-run", stdout=io.StringIO())


def test_the_committed_schema_is_current() -> None:
    out = io.StringIO()
    call_command("spectacular", "--validate", "--fail-on-warn", stdout=out)
    committed = (BACKEND.parent / "contracts" / "openapi.yaml").read_text()
    assert yaml.safe_load(out.getvalue()) == yaml.safe_load(committed)


def load_settings(**env: str) -> subprocess.CompletedProcess[str]:
    script = (
        "from config import settings as s;"
        "print(s.SESSION_COOKIE_NAME, s.SESSION_COOKIE_SECURE, s.CSRF_COOKIE_SECURE, s.AUTH_MODE)"
    )
    base = {
        "PATH": os.environ["PATH"],
        "ODX_SECRET_KEY": "synthetic",
        "ODX_PUBLIC_ORIGIN": "http://localhost:8080",
        "ODX_DB_HOST": "db",
        "ODX_DB_PASSWORD": "synthetic",
        "ODX_OIDC_ISSUER": "https://id.example.com",
        "ODX_OIDC_CLIENT_ID": "synthetic",
        "ODX_OIDC_CLIENT_SECRET": "synthetic",
    }
    return subprocess.run(
        [sys.executable, "-c", script], cwd=BACKEND, env=base | env, capture_output=True, text=True
    )


def test_https_gets_secure_host_cookies_and_localhost_does_not() -> None:
    assert load_settings().stdout.split() == ["odx_session", "False", "False", "local"]
    secure = load_settings(ODX_PUBLIC_ORIGIN="https://garage.example.com", ODX_AUTH_MODE="oidc")
    assert secure.stdout.split() == ["__Host-odx_session", "True", "True", "oidc"]


@pytest.mark.parametrize(
    ("name", "value"),
    [
        ("ODX_SECRET_KEY", ""),
        ("ODX_DB_PASSWORD", ""),
        ("ODX_AUTH_MODE", "open"),
        ("ODX_PUBLIC_ORIGIN", "http://garage.example.com"),
        ("ODX_PUBLIC_ORIGIN", "https://garage.example.com/app"),
        ("ODX_SESSION_ABSOLUTE_DAYS", "0"),
        ("ODX_SESSION_IDLE_DAYS", "-1"),
    ],
)
def test_bad_deployment_settings_stop_the_server(name: str, value: str) -> None:
    result = load_settings(**{name: value})
    assert result.returncode != 0
    assert name in result.stderr.splitlines()[-1]


@pytest.mark.parametrize("mode", ["hybrid", "oidc"])
@pytest.mark.parametrize(
    ("name", "value"),
    [
        ("ODX_OIDC_ISSUER", ""),
        ("ODX_OIDC_CLIENT_ID", ""),
        ("ODX_OIDC_CLIENT_SECRET", ""),
        ("ODX_OIDC_ISSUER", "http://id.example.com"),
        ("ODX_OIDC_ISSUER", "https://id.example.com?tenant=1"),
        ("ODX_OIDC_ISSUER", "https://id.example.com/.well-known/openid-configuration"),
        ("ODX_OIDC_ISSUER", "https://user@id.example.com"),
    ],
)
def test_provider_settings_matter_only_with_a_provider(mode: str, name: str, value: str) -> None:
    result = load_settings(**{name: value, "ODX_AUTH_MODE": mode})
    assert result.returncode != 0
    assert name in result.stderr.splitlines()[-1]
    assert load_settings(**{name: value}).returncode == 0


@pytest.mark.parametrize(
    "issuer",
    ["http://id.localhost:1411", "http://127.0.0.1:1411/", "https://id.example.com/realms/home/"],
)
def test_an_issuer_may_be_local_or_have_a_path(issuer: str) -> None:
    result = load_settings(ODX_OIDC_ISSUER=issuer, ODX_AUTH_MODE="hybrid")
    assert result.returncode == 0, result.stderr
