"""Installed apps that live through one upgrade. tools/rehearse-pwa-upgrade.sh performs it."""

import fcntl
import os
import time
from collections.abc import Callable, Iterator
from pathlib import Path
from typing import Any
from uuid import uuid4

import pytest
from installed import REHEARSAL, InstalledApp
from phone import eventually
from playwright.sync_api import Playwright, sync_playwright


def pytest_collection_finish(session: pytest.Session) -> None:
    (REHEARSAL / "expected").write_text(str(len(session.items)))


@pytest.fixture(scope="session")
def playwright() -> Iterator[Playwright]:
    with sync_playwright() as playwright:
        yield playwright


@pytest.fixture
def slot() -> Iterator[Callable[[], Callable[[], None]]]:
    """Room for one more browser. A computer that starts six at once measures only itself."""
    held: list[Any] = []

    def take() -> Callable[[], None]:
        while True:
            for number in range(int(os.environ.get("ODX_BROWSERS", "3"))):
                file = (REHEARSAL / f"slot-{number}").open("w")
                try:
                    fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError:
                    file.close()
                    continue
                held.append(file)
                return file.close
            time.sleep(0.2)

    yield take
    for file in held:
        file.close()


@pytest.fixture
def app(
    playwright: Playwright, slot: Callable[[], Callable[[], None]], tmp_path: Path
) -> Iterator[InstalledApp]:
    """An installed app of the previous release, signed in, with one motorcycle."""
    app = InstalledApp(playwright, tmp_path / "home", f"rider-{uuid4().hex[:8]}", slot)
    try:
        app.install()
        yield app
    finally:
        app.close()


@pytest.fixture
def upgrade() -> Iterator[Callable[[], None]]:
    """Wait until every story is ready and the installation runs the next release."""
    ready = REHEARSAL / f"ready-{uuid4()}"

    def wait() -> None:
        ready.touch()
        eventually((REHEARSAL / "upgraded").exists, seconds=600)

    yield wait
    ready.touch()  # A story that failed early must not hold up the others.
