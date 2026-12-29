from collections.abc import Callable
from typing import Any

import pytest
from django.test import Client

from apps.accounts.models import User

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
        if response.status_code == 200:
            self.token = response.json()["csrf_token"]
        return response

    def patch(self, path: str, body: Any) -> Any:
        return self.http.patch(
            f"/api/v1/{path}",
            data=body,
            content_type="application/json",
            headers={"X-CSRFToken": self.token},
        )

    def login(self, username: str = "sari", password: str = PASSWORD) -> Any:
        self.session()
        return self.post("auth/login/", {"username": username, "password": password})


@pytest.fixture
def browser() -> Browser:
    return Browser()


@pytest.fixture
def new_browser() -> Callable[[], Browser]:
    return Browser


@pytest.fixture
def owner(db: None) -> User:
    return User.objects.create_superuser("owner", PASSWORD)


@pytest.fixture
def sari(db: None) -> User:
    return User.objects.create_user("sari", PASSWORD, display_name="Sari Wulandari")
