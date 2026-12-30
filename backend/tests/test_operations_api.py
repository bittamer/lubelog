from datetime import timedelta
from typing import Any

import pytest
from django.conf import settings as django_settings
from django.db import DatabaseError
from django.utils import timezone

from apps.accounts.models import User
from apps.operations import configuration, worker
from apps.operations.models import WorkerHeartbeat

from .conftest import Browser

CONFIG = "operations/config/"


def test_configuration_is_closed_to_anonymous_requests(browser: Browser, db: None) -> None:
    response = browser.get(CONFIG)
    assert response.status_code == 401
    assert response.json()["code"] == "not_authenticated"


def test_configuration_is_closed_to_ordinary_accounts(browser: Browser, sari: User) -> None:
    sari.is_staff = True  # Staff alone is not an administrator.
    sari.save()
    browser.login()
    response = browser.get(CONFIG)
    assert response.status_code == 403
    assert response.json() == {
        "code": "permission_denied",
        "detail": "Only an installation administrator can do this.",
        "field_errors": {},
    }


def test_an_administrator_sees_settings_and_masked_secrets(
    browser: Browser, owner: User, monkeypatch: pytest.MonkeyPatch
) -> None:
    secrets = {"ODX_SECRET_KEY": "first-Synthetic/secret", "ODX_DB_PASSWORD": "second-one"}
    readers = {name: lambda value=value: value for name, value in secrets.items()}
    browser.login("owner")
    monkeypatch.setattr(configuration, "SECRETS", readers | {"ODX_UNSET": lambda: ""})
    response = browser.get(CONFIG)
    assert response.status_code == 200
    assert response["Cache-Control"] == "no-store"
    body = response.json()
    database = django_settings.DATABASES["default"]
    assert body == {
        "version": django_settings.VERSION,
        "auth_mode": "local",
        "public_origin": "http://localhost:8080",
        "session_idle_days": 30,
        "session_absolute_days": 180,
        "shared_session_idle_minutes": 60,
        "shared_session_absolute_hours": 12,
        "reauth_minutes": 10,
        "database": {
            "host": database["HOST"],
            "port": int(str(database["PORT"])),
            "name": database["NAME"],
        },
        "worker": {"status": "missing", "last_seen_at": None},
        "backup": {
            "scope": "complete",
            "includes_media": True,
            "replicated": False,
            "replication": {"status": "off", "waiting": 0, "last_copied_at": None},
        },
        # Secrets of different lengths look the same.
        "secrets": [
            {"name": "ODX_SECRET_KEY", "configured": True, "value": "********"},
            {"name": "ODX_DB_PASSWORD", "configured": True, "value": "********"},
            {"name": "ODX_UNSET", "configured": False, "value": ""},
        ],
    }


def test_no_real_secret_appears_in_the_response(browser: Browser, owner: User) -> None:
    browser.login("owner")
    text = browser.get(CONFIG).content.decode()
    names = {"ODX_SECRET_KEY", "ODX_DB_PASSWORD", "ODX_OIDC_CLIENT_SECRET", "ODX_NTFY_TOKEN"}
    assert set(configuration.SECRETS) == names
    for name in names:
        secret = str(configuration.SECRETS[name]())
        assert secret
        # Not even a recognizable piece of it.
        pieces = {secret[i : i + 6] for i in range(max(len(secret) - 5, 1))}
        assert not [piece for piece in pieces if piece in text]


def test_configuration_reports_the_worker(browser: Browser, owner: User) -> None:
    worker.beat()
    browser.login("owner")
    assert browser.get(CONFIG).json()["worker"]["status"] == "ok"


@pytest.mark.django_db
def test_readiness_needs_a_recent_worker(browser: Browser) -> None:
    def ready() -> tuple[int, Any]:
        response = browser.get("ready/")
        return response.status_code, response.json()

    assert ready() == (503, {"status": "unavailable", "database": "ok", "worker": "missing"})
    worker.beat()
    assert ready() == (200, {"status": "ok", "database": "ok", "worker": "ok"})
    WorkerHeartbeat.objects.update(seen_at=timezone.now() - timedelta(minutes=5))
    assert ready() == (503, {"status": "unavailable", "database": "ok", "worker": "stale"})
    # The web process itself is fine, so its container stays healthy.
    assert browser.get("health/").status_code == 200


def test_liveness_ignores_the_database_and_readiness_does_not(
    browser: Browser, monkeypatch: pytest.MonkeyPatch
) -> None:
    def fail(*_: Any) -> None:
        raise DatabaseError("connection to 10.0.0.1 failed for user odometrix")

    monkeypatch.setattr(worker, "last_seen", fail)
    assert browser.get("live/").json() == {"status": "ok"}  # This test has no database access.
    response = browser.get("ready/")
    assert response.status_code == 503
    assert response.json() == {
        "status": "unavailable",
        "database": "unavailable",
        "worker": "unknown",
    }
