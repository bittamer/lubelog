from collections.abc import Callable, Iterator
from datetime import timedelta
from pathlib import Path
from typing import Any

import pytest
from django.test import Client
from django.test.client import BOUNDARY, MULTIPART_CONTENT, encode_multipart
from django.utils import timezone

from apps.accounts.models import User, UserSession

from .fake_provider import FakeProvider

PASSWORD = "synthetic-Passphrase-42"


class Browser:
    """A client that enforces CSRF and follows the token, as the Flutter app does."""

    def __init__(self) -> None:
        self.http = Client(enforce_csrf_checks=True)
        self.token = ""

    def get(self, path: str) -> Any:
        return self.http.get(f"/api/v1/{path}")

    def session(self) -> Any:
        body = self.get("auth/session/").json()
        self.token = body["csrf_token"]
        return body

    def post(self, path: str, body: Any = None, **headers: str) -> Any:
        response = self.http.post(
            f"/api/v1/{path}",
            data=body if body is not None else {},
            content_type="application/json",
            headers={"X-CSRFToken": self.token, **headers},
        )
        if response.status_code == 200:  # Signing in or out replaces the token.
            self.token = response.json().get("csrf_token", self.token)
        return response

    def patch(self, path: str, body: Any) -> Any:
        return self.http.patch(
            f"/api/v1/{path}",
            data=body,
            content_type="application/json",
            headers={"X-CSRFToken": self.token},
        )

    def delete(self, path: str) -> Any:
        return self.http.delete(f"/api/v1/{path}", headers={"X-CSRFToken": self.token})

    def upload(self, path: str, **files: Any) -> Any:
        return self.http.put(
            f"/api/v1/{path}",
            data=encode_multipart(BOUNDARY, files),
            content_type=MULTIPART_CONTENT,
            headers={"X-CSRFToken": self.token},
        )

    def login(self, username: str = "sari", password: str = PASSWORD, **more: Any) -> Any:
        self.session()
        return self.post("auth/login/", {"username": username, "password": password, **more})

    @property
    def record(self) -> UserSession:
        """What the server knows about this browser's session."""
        return UserSession.objects.get(session_key=self.http.cookies["odx_session"].value)

    def age(self, **changes: float) -> None:
        """Move the session's times into the past, by seconds."""
        now = timezone.now()
        UserSession.objects.filter(pk=self.record.pk).update(
            **{name: now - timedelta(seconds=age) for name, age in changes.items()}
        )

    def start_oidc(self, return_to: str = "/", path: str = "login", **more: Any) -> str:
        """Press the provider's button. Returns the address the browser would open."""
        self.session()
        response = self.post(f"auth/oidc/{path}/", {"return_to": return_to, **more})
        assert response.status_code == 200, response.content
        url: str = response.json()["authorization_url"]
        return url

    def callback(self, answer: dict[str, str]) -> str:
        """Come back from the provider. Returns the page Django opens next."""
        response = self.http.get("/auth/callback", answer)
        assert response.status_code == 302
        assert response["Cache-Control"] == "no-store"
        self.session()  # The page that opens next asks who is signed in.
        return str(response["Location"])

    def oidc(self, provider: "FakeProvider", return_to: str = "/", **claims: Any) -> str:
        return self.callback(provider.approve(self.start_oidc(return_to), **claims))


@pytest.fixture(autouse=True)
def media(tmp_path: Path, settings: Any) -> Path:
    """Every test has its own media and backup directories, so none writes into a real one."""
    settings.MEDIA_ROOT = tmp_path / "media"
    settings.BACKUP_ROOT = tmp_path / "scheduled"
    return tmp_path / "media"


@pytest.fixture
def browser() -> Browser:
    return Browser()


@pytest.fixture
def new_browser() -> Callable[[], Browser]:
    return Browser


@pytest.fixture
def provider(settings: Any) -> Iterator[FakeProvider]:
    """A hybrid installation beside a provider that can misbehave."""
    with FakeProvider() as fake:
        settings.AUTH_MODE = "hybrid"
        settings.OIDC_ISSUER = fake.issuer
        settings.OIDC_CLIENT_ID = fake.client_id
        yield fake


@pytest.fixture
def owner(db: None) -> User:
    return User.objects.create_superuser("owner", PASSWORD)


@pytest.fixture
def sari(db: None) -> User:
    return User.objects.create_user("sari", PASSWORD, display_name="Sari Wulandari")
