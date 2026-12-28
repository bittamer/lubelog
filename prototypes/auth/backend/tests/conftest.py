import json
from types import SimpleNamespace
from typing import Any

import pytest
from django.test import Client

from accounts import provider as provider_module
from accounts import sessions

from .fake_provider import FakeProvider


class Browser:
    """A cookie jar that calls the API the way the Flutter client does, with CSRF enforced."""

    def __init__(self, fake: FakeProvider):
        self.fake = fake
        self.http = Client(enforce_csrf_checks=True)

    def get(self, path: str, data: Any = None) -> Any:
        return self.http.get(path, data, secure=True)

    def session(self) -> dict[str, Any]:
        return self.get("/api/v1/auth/session").json()

    def send(self, method: str, path: str, data: Any = None, **headers: str) -> Any:
        sent = {"X-CSRFToken": self.session()["csrf_token"], "Origin": "https://app.example.test"}
        sent.update({key.replace("_", "-"): value for key, value in headers.items()})
        return self.http.generic(
            method,
            path,
            json.dumps(data or {}),
            content_type="application/json",
            headers=sent,
            secure=True,
        )

    def post(self, path: str, data: Any = None, **headers: str) -> Any:
        return self.send("POST", path, data, **headers)

    def begin(self, **data: Any) -> str:
        response = self.post("/api/v1/auth/login", data)
        assert response.status_code == 200, response.content
        return response.json()["authorization_url"]

    def finish(self, params: dict[str, str]) -> str:
        response = self.get("/auth/callback", params)
        assert response.status_code == 302
        return response["Location"]

    def sign_in(self, **data: Any) -> str:
        return self.finish(self.fake.authorize(self.begin(**data)))

    @property
    def signed_in(self) -> bool:
        return self.session()["account"] is not None


@pytest.fixture
def fake(settings):
    provider = FakeProvider()
    settings.OIDC_ISSUER = provider.issuer
    provider_module.reset_client()
    yield provider
    provider.down()
    provider_module.reset_client()


@pytest.fixture
def browser(fake, db):
    return Browser(fake)


@pytest.fixture
def new_browser(fake, db):
    return lambda: Browser(fake)


@pytest.fixture
def clock(monkeypatch):
    """Move only the session policy clock. Token validation keeps real time."""
    import time

    state = SimpleNamespace(offset=0)
    monkeypatch.setattr(sessions, "time", SimpleNamespace(time=lambda: time.time() + state.offset))
    return state
