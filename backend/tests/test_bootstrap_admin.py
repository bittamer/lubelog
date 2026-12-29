import io
import threading
from typing import Any

import pytest
from django.core.management import CommandError, call_command
from django.db import connection

from apps.accounts import services
from apps.accounts.models import User

from .conftest import PASSWORD, Browser
from .fake_provider import FakeProvider

pytestmark = pytest.mark.django_db


def bootstrap(monkeypatch: pytest.MonkeyPatch, *args: str, password: str | None = PASSWORD) -> str:
    if password is None:
        monkeypatch.delenv("ODX_BOOTSTRAP_PASSWORD", raising=False)
    else:
        monkeypatch.setenv("ODX_BOOTSTRAP_PASSWORD", password)
    out = io.StringIO()
    call_command("bootstrap_admin", *args, stdout=out)
    return out.getvalue()


@pytest.mark.parametrize("mode", ["local", "hybrid"])
def test_fresh_installation_to_first_sign_in(
    monkeypatch: pytest.MonkeyPatch, browser: Browser, settings: Any, mode: str
) -> None:
    settings.AUTH_MODE = mode
    assert browser.login("owner").status_code == 401

    out = bootstrap(monkeypatch, "--username", "owner", "--display-name", "Sari Wulandari")
    assert "Created administrator" in out
    assert PASSWORD not in out

    user = browser.login("owner").json()["user"]
    assert user["is_administrator"] is True
    assert user["display_name"] == "Sari Wulandari"


def test_password_from_standard_input(monkeypatch: pytest.MonkeyPatch, browser: Browser) -> None:
    monkeypatch.setattr("sys.stdin", io.StringIO(f"{PASSWORD}\n"))
    bootstrap(monkeypatch, "--username", "owner", "--password-stdin", password=None)
    assert browser.login("owner").status_code == 200


def test_username_from_the_environment(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("ODX_BOOTSTRAP_USERNAME", "owner")
    bootstrap(monkeypatch)
    assert User.objects.get().username == "owner"


def test_a_second_run_refuses_and_changes_nothing(
    monkeypatch: pytest.MonkeyPatch, browser: Browser
) -> None:
    bootstrap(monkeypatch, "--username", "owner")
    before = User.objects.values().get()
    for username in ("owner", "someone-else"):
        with pytest.raises(CommandError, match="Nothing was changed"):
            bootstrap(monkeypatch, "--username", username, password="another-Passphrase-77")
    assert User.objects.values().get() == before


def test_if_missing_makes_repeated_setup_succeed(monkeypatch: pytest.MonkeyPatch) -> None:
    bootstrap(monkeypatch, "--username", "owner", "--if-missing")
    before = User.objects.values().get()
    for password in ("another-Passphrase-77", None):
        out = bootstrap(monkeypatch, "--username", "owner", "--if-missing", password=password)
        assert "Nothing was changed" in out
    assert User.objects.values().get() == before


def test_an_ordinary_account_is_never_promoted(monkeypatch: pytest.MonkeyPatch, sari: User) -> None:
    with pytest.raises(CommandError, match="Nothing was created"):
        bootstrap(monkeypatch, "--username", "SARI")
    sari.refresh_from_db()
    assert not sari.is_superuser
    assert User.objects.count() == 1


@pytest.mark.parametrize(
    ("username", "password", "message"),
    [
        ("owner", "short", "too short"),
        ("owner", "1qaz2wsx3edc", "too common"),
        ("owner", "123456789012345", "entirely numeric"),
        ("not a name", PASSWORD, "valid username"),
        ("", PASSWORD, "--username"),
        ("owner", None, "Supply a password"),
    ],
)
def test_unusable_input_creates_nothing(
    monkeypatch: pytest.MonkeyPatch, username: str, password: str | None, message: str
) -> None:
    monkeypatch.setattr("sys.stdin", io.StringIO())
    with pytest.raises(CommandError, match=message):
        bootstrap(monkeypatch, "--username", username, password=password)
    assert not User.objects.exists()


def test_oidc_mode_creates_an_administrator_without_a_password(
    monkeypatch: pytest.MonkeyPatch, settings: Any
) -> None:
    settings.AUTH_MODE = "oidc"
    with pytest.raises(CommandError, match="do not supply a password"):
        bootstrap(monkeypatch, "--username", "owner")
    out = bootstrap(monkeypatch, "--username", "owner", password=None)
    assert "cannot sign in until it is linked" in out
    owner = User.objects.get()
    assert owner.is_superuser
    assert not owner.has_usable_password()


@pytest.mark.django_db(transaction=True)
def test_simultaneous_runs_create_one_administrator() -> None:
    barrier = threading.Barrier(4)
    results: list[str] = []

    def run(name: str) -> None:
        barrier.wait()
        try:
            services.bootstrap_administrator(username=name, password=PASSWORD)
            results.append("created")
        except services.AdministratorExists:
            results.append("refused")
        finally:
            connection.close()

    threads = [threading.Thread(target=run, args=(f"owner{i}",)) for i in range(4)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    assert sorted(results) == ["created", "refused", "refused", "refused"]
    assert User.objects.count() == 1


def test_an_administrator_can_be_tied_to_a_provider_account(
    monkeypatch: pytest.MonkeyPatch, browser: Browser, provider: FakeProvider, settings: Any
) -> None:
    settings.AUTH_MODE = "oidc"
    subject = ("--oidc-subject", "subject-sari")
    out = bootstrap(monkeypatch, "--username", "owner", *subject, password=None)
    assert "cannot sign in" not in out
    assert browser.oidc(provider) == "/"
    user = browser.session()["user"]
    assert (user["username"], user["is_administrator"]) == ("owner", True)
    assert User.objects.count() == 1


def test_a_provider_account_in_use_is_not_taken_over(
    monkeypatch: pytest.MonkeyPatch, browser: Browser, provider: FakeProvider, settings: Any
) -> None:
    browser.oidc(provider)
    subject = ("--oidc-subject", "subject-sari")
    with pytest.raises(CommandError, match="Nothing was created"):
        bootstrap(monkeypatch, "--username", "owner", *subject)
    settings.AUTH_MODE = "local"
    with pytest.raises(CommandError, match="no provider"):
        bootstrap(monkeypatch, "--username", "owner", *subject)
    assert not User.objects.get().is_superuser
