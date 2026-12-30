#!/usr/bin/env python3
"""Upgrade this installation to another local image, or go back. Run it on the application host.

    tools/upgrade.py check odometrix:0.2.0     whether the upgrade could start. Changes nothing
    tools/upgrade.py run odometrix:0.2.0       check, copy a recovery point elsewhere, migrate
    tools/upgrade.py recover --yes             the previous image and its backup, from elsewhere
    tools/upgrade.py finish                    look whether an interrupted upgrade is complete

It never pulls or pushes an image. COMPOSE_ENV_FILES names another file than .env, and the state of
the last upgrade is kept beside it. Needs only Python and Docker. See docs/upgrade.md.
"""

import argparse
import contextlib
import fcntl
import json
import math
import os
import re
import signal
import subprocess
import sys
import tempfile
import time
from datetime import UTC, datetime
from pathlib import Path
from typing import Any
from uuid import uuid4

ROOT = Path(__file__).resolve().parents[1]
SETTING = "ODX_IMAGE"
APP = ("web", "worker")
# A name without a registry, and a tag that stands for one build.
VERSIONED = re.compile(r"[a-z0-9][a-z0-9_.-]*:(?!(?:latest|local)$)[A-Za-z0-9_][A-Za-z0-9_.-]*")
GIB = 1024**3
STOP_SECONDS = 90  # The worker finishes its job first. Copying a backup takes turns of a minute.
START_SECONDS = 300
ASK = """
import os, sys, urllib.error, urllib.parse, urllib.request
host = urllib.parse.urlsplit(os.environ["ODX_PUBLIC_ORIGIN"]).netloc
for path in sys.argv[1:]:
    request = urllib.request.Request("http://127.0.0.1:8000" + path, headers={"Host": host})
    try:
        print(urllib.request.urlopen(request, timeout=10).status)
    except urllib.error.HTTPError as error:
        print(error.code)
"""


class Failed(Exception):
    """Something the operator has to know. Never names the destination or a secret."""


class Interrupted(BaseException):
    """The terminal went away or somebody ended this. Leave the installation in a known state."""


def docker(*arguments: str, image: str = "", show: bool = False) -> str:
    """Run Docker and return what it says, or show it at once. An image overrides the env file."""
    environment = {**os.environ, SETTING: image} if image else None
    done = subprocess.run(
        ["docker", *arguments],
        env=environment,
        text=True,
        stdin=subprocess.DEVNULL,
        # Ctrl-C reaches this script alone, which then decides what happens to the rest.
        start_new_session=True,
        stdout=None if show else subprocess.PIPE,
        stderr=None if show else subprocess.PIPE,
    )
    if done.returncode:
        what = " ".join(arguments[:2] if arguments[0] == "compose" else arguments[:1])
        raise Failed((done.stderr or "").strip()[-1000:] or f"docker {what} failed. See above.")
    return done.stdout or ""


def compose(*arguments: str, image: str = "", show: bool = False) -> str:
    return docker("compose", "--progress", "quiet", *arguments, image=image, show=show)


def operate(image: str, *command: str, show: bool = True) -> str:
    """Run a command in a container of its own, with the worker's settings and volumes."""
    name = f"odometrix-upgrade-{uuid4().hex[:12]}"
    options = ("--rm", "--no-deps", "-T", "--name", name)
    try:
        return compose("run", *options, "worker", *command, image=image, show=show)
    except BaseException:
        # Without its client the container would go on, for instance with a restore.
        with contextlib.suppress(Failed):
            docker("rm", "--force", name)
        raise


def manage(image: str, *command: str) -> None:
    operate(image, "python", "manage.py", *command)


def image_id(name: str) -> str:
    """Empty if this computer does not have the image."""
    try:
        return docker("image", "inspect", "--format", "{{.Id}}", name).strip()
    except Failed:
        return ""


def containers() -> dict[str, dict[str, Any]]:
    """What Docker knows about each service that has a container."""
    found = compose("ps", "--all", "--quiet", *APP, "db").split()
    described = json.loads(docker("inspect", *found)) if found else []
    return {one["Config"]["Labels"]["com.docker.compose.service"]: one for one in described}


def is_healthy(container: dict[str, Any] | None) -> bool:
    state = (container or {}).get("State", {})
    return bool(state.get("Running") and state.get("Health", {}).get("Status") == "healthy")


def answers(*paths: str) -> list[str]:
    try:
        return compose("exec", "-T", "web", "python", "-c", ASK, *paths).split()
    except Failed:
        return []


def stamp() -> str:
    return f"{datetime.now(UTC):%Y%m%dT%H%M%SZ}"


def step(text: str) -> None:
    print(f"== {text}", flush=True)


class Files:
    """The env file that chooses the image, and beside it what the last upgrade left behind."""

    def __init__(self) -> None:
        self.env = (ROOT / os.environ.get("COMPOSE_ENV_FILES", ".env")).resolve()
        self.state = self.env.with_name(f"{self.env.name}.upgrade")
        if not self.env.is_file():
            raise Failed("There is no .env, or COMPOSE_ENV_FILES does not name exactly one file.")
        if SETTING in os.environ:
            raise Failed(f"{SETTING} is set in this shell and would win over .env. Unset it first.")

    def read(self) -> dict[str, Any]:
        return dict(json.loads(self.state.read_text())) if self.state.is_file() else {}

    def note(self, upgrade: dict[str, Any]) -> None:
        if upgrade:
            self._replace(self.state, json.dumps(upgrade, indent=2) + "\n")
        else:
            self.state.unlink(missing_ok=True)

    def select(self, image: str) -> None:
        """From now on every docker compose command here uses this image."""
        lines = self.env.read_text().splitlines()
        others = [line for line in lines if not re.match(rf"\s*(export\s+)?{SETTING}\s*=", line)]
        at = next((n for n, line in enumerate(lines) if line not in others), len(others))
        self._replace(self.env, "\n".join([*others[:at], f"{SETTING}={image}", *others[at:], ""]))

    def _replace(self, path: Path, content: str) -> None:
        """All or nothing, and readable by its owner only, because .env holds secrets."""
        descriptor, temporary = tempfile.mkstemp(prefix=f"{path.name}.", dir=path.parent)
        try:
            with os.fdopen(descriptor, "w") as stream:
                stream.write(content)
                stream.flush()
                os.fsync(stream.fileno())
            os.replace(temporary, path)
        except BaseException:
            os.unlink(temporary)
            raise


# Before anything changes


def check(target: str, keep_free: float) -> bool:
    """Look at everything an upgrade needs. The running containers are only asked, never changed."""
    failed = False

    def report(passed: bool, claim: str, hint: str) -> bool:
        nonlocal failed
        print(f"ok    {claim}" if passed else f"FAIL  {claim}. {hint}", flush=True)
        failed |= not passed
        return passed

    named = report(
        bool(VERSIONED.fullmatch(target)),
        "The image has a version and no registry",
        "Use a name like odometrix:0.2.0, not latest or local",
    )
    there = report(
        named and bool(image_id(target)),
        "The image is on this computer",
        "Build it, or load it with docker load. Nothing is ever pulled",
    )
    if there:
        kind = docker("image", "inspect", "--format", "{{.Architecture}}", target).strip()
        host = docker("version", "--format", "{{.Server.Arch}}").strip()
        there = report(
            kind == host, "The image is for this computer", f"It is for {kind}, not {host}"
        )
        services = json.loads(compose("config", "--format", "json", image=target))["services"]
        there &= report(
            all(services[one]["image"] == target for one in APP),
            f"{SETTING} chooses the image of web and worker",
            "A file in COMPOSE_FILE names another one",
        )

    now = containers()
    healthy = [
        report(
            is_healthy(now.get(service)), f"{service} is healthy", "See docker compose ps and logs"
        )
        for service in (*APP, "db")
    ]
    if all(healthy):
        running = {now[service]["Image"] for service in APP}
        report(len(running) == 1, "Web and worker run one image", "Restart them together first")
        report(image_id(target) not in running, "The image is not the running one", "Nothing to do")
        report(
            all(image_id(one) for one in running),
            "The running image is still here to go back to",
            "Build or load that version again and start it first",
        )
        ready = answers("/api/v1/ready/")
        report(ready == ["200"], "The installation is ready", f"It answers {ready or 'nothing'}")
    if healthy[-1]:
        size, free = database_space()
        needed = 2 * size + int(keep_free * GIB)
        report(
            free >= needed,
            "The database has room for the migrations",
            f"It needs {needed / GIB:.1f} GiB and has {free / GIB:.1f}",
        )
        if there:  # The rest is known to the new version only.
            try:
                manage(target, "check_upgrade", f"--keep-free={keep_free}")
            except Failed:
                report(
                    False,
                    "The new version can take over",
                    "It says why above. An image from "
                    "before tools/upgrade.py existed cannot, and going back is recover",
                )
    return not failed


def database_space() -> tuple[int, int]:
    """Bytes in the database, and bytes free on its disk."""
    size = "SELECT pg_database_size(current_database())"
    script = (
        f'df -Pk "$PGDATA" | tail -n 1 && psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atc "{size}"'
    )
    disk, database = compose("exec", "-T", "db", "sh", "-c", script).splitlines()
    return int(database), int(disk.split()[-3]) * 1024


# Upgrading


def run(files: Files, target: str, keep_free: float) -> None:
    before = files.read()
    if before.get("state") == "recovering":
        raise Failed("Recovery did not finish. Retry tools/upgrade.py recover --yes first.")
    if before.get("state") == "migrating":
        raise Failed(
            "The last upgrade did not finish. Finish it with docker compose up --detach --wait and "
            "tools/upgrade.py finish, or go back with tools/upgrade.py recover."
        )
    target_id = image_id(target)
    if not check(target, keep_free):
        raise Failed("The upgrade did not start. The installation runs on as before.")
    now = stamp()
    previous = keep_previous()
    backup = f"odometrix-before-upgrade-{now}.tar.gz"
    archive = f"/backups/{backup}"

    step("Stopping web and worker, so that the recovery point misses nothing.")
    try:
        stop()
        step("Making the recovery point with the previous version and copying it elsewhere.")
        manage(previous, "backup_installation", f"--output={archive}")
        manage(previous, "replicate_backup", f"--input={archive}")
        if not target_id or image_id(target) != target_id:
            raise Failed("The target image changed during the upgrade. Check the build again.")
        upgrade = {
            "state": "migrating",
            "started_at": now,
            "previous": {"image": previous, "id": image_id(previous)},
            "target": {"image": target, "id": target_id},
            "backup": {"name": backup, "sha256": checksum(previous, archive)},
        }
        files.note(upgrade)
        files.select(target)
    except BaseException:
        # Nothing was migrated. First of all the same containers go on, whatever else fails.
        ignore_signals()
        restart()
        files.note(before)
        step("The previous version runs again. Its data is unchanged.")
        raise

    step(f"Migrating the database with {target}.")
    try:
        manage(target, "migrate", "--noinput")
        start()
        verify(upgrade["target"]["id"])
    except BaseException as error:
        raise Failed(
            f"{error or type(error).__name__}\nThe upgrade did not finish. Look at docker compose "
            "logs, or go back with tools/upgrade.py recover --yes."
        ) from error
    files.note({**upgrade, "state": "done"})
    step(f"Upgraded to {target}. Now sign in and open a record.")
    print(f"To go back: tools/upgrade.py recover. Until then keep {previous} and {backup}.")


def keep_previous() -> str:
    """A name that stays with the running image. Its own may be taken by the next build."""
    running = containers()["web"]
    name, identity = running["Config"]["Image"], running["Image"]
    if VERSIONED.fullmatch(name) and image_id(name) == identity:
        return str(name)
    kept = f"odometrix:kept-{identity.removeprefix('sha256:')[:12]}"
    docker("tag", identity, kept)
    return kept


def checksum(image: str, archive: str) -> str:
    return operate(image, "sha256sum", archive, show=False).split()[0]


def stop() -> None:
    compose("stop", "--timeout", str(STOP_SECONDS), *APP)


def start() -> None:
    """Web first, because the worker expects a database that is up to date."""
    for service in APP:
        compose(
            "up", "--detach", "--no-deps", "--wait", "--wait-timeout", str(START_SECONDS), service
        )


def restart() -> None:
    """The very same containers as before, even if the Compose files changed since."""
    stop()  # An interrupted one is still under way, and its containers would count as started.
    compose("start", *APP)
    until = time.monotonic() + START_SECONDS
    while not all(is_healthy(containers().get(service)) for service in APP):
        if time.monotonic() > until:
            raise Failed("Web and worker were started again but are not healthy.")
        time.sleep(1)


def verify(identity: str) -> None:
    now = containers()
    for service in APP:
        if not is_healthy(now.get(service)) or now[service]["Image"] != identity:
            raise Failed(f"{service} is not healthy with the expected image.")
    compose("exec", "-T", "web", "python", "manage.py", "migrate", "--check")
    paths = ("/api/v1/ready/", "/sign-in", "/api/v1/auth/session/", "/api/v1/garages/")
    if (found := answers(*paths)) != ["200", "200", "200", "401"]:
        raise Failed(f"The installation does not answer as expected: {found}.")
    step("Web and worker are healthy and ready. Sign-in answers, and garages stay private.")


def finish(files: Files) -> None:
    """After an interruption: whatever .env chose is running, so look whether it is complete."""
    upgrade = files.read()
    if upgrade.get("state") != "migrating":
        raise Failed("No upgrade is unfinished.")
    verify(upgrade["target"]["id"])
    files.note({**upgrade, "state": "done"})


# Going back


def recover(files: Files, agreed: bool) -> None:
    upgrade = files.read()
    if upgrade.get("state") not in {"migrating", "done", "recovering"}:
        raise Failed("There is no upgrade to go back from.")
    previous, backup = upgrade["previous"], upgrade["backup"]
    if image_id(previous["image"]) != previous["id"]:
        raise Failed(f"{previous['image']} is missing or another build. Load the previous image.")
    if not agreed:
        raise Failed(
            f"This replaces the database with {backup['name']}, from before the upgrade of "
            f"{upgrade['started_at']}. Everything entered since is lost. Pass --yes to go ahead."
        )
    compose("up", "--detach", "--no-deps", "--no-recreate", "--wait", "db")
    step("Fetching the recovery point from elsewhere.")
    archive = f"/backups/odometrix-fetched-{stamp()}.tar.gz"
    manage(previous["image"], "fetch_backup", f"--name={backup['name']}", f"--output={archive}")
    if checksum(previous["image"], archive) != backup["sha256"]:
        raise Failed("The archive is not the one this upgrade made. Nothing was changed.")

    # A restore can commit before its client reports success. Never automatically
    # start the newer image against a database that may already have gone back.
    files.note({**upgrade, "state": "recovering"})
    step(f"Restoring it with {previous['image']}.")
    stop()
    manage(previous["image"], "restore_installation", f"--input={archive}", "--yes")
    files.select(previous["image"])
    start()
    verify(previous["id"])
    files.note({**upgrade, "state": "recovered"})
    operate(previous["image"], "rm", archive)
    step(f"Back on {previous['image']} with the data from before. Now sign in and open a record.")


def ignore_signals() -> None:
    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, signal.SIG_IGN)


def interrupt(number: int, _: Any) -> None:
    raise Interrupted(signal.Signals(number).name)


def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("check", "run"):
        command = commands.add_parser(name)
        command.add_argument("image")
        command.add_argument("--keep-free", type=float, default=1, metavar="GIB")
    commands.add_parser("finish")
    commands.add_parser("recover").add_argument("--yes", action="store_true")
    arguments = parser.parse_args()
    if hasattr(arguments, "keep_free") and (
        not math.isfinite(arguments.keep_free) or arguments.keep_free < 0
    ):
        parser.error("--keep-free must be a finite nonnegative number")
    os.chdir(ROOT)
    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        if signal.getsignal(number) != signal.SIG_IGN:  # As nohup leaves it.
            signal.signal(number, interrupt)
    try:
        files = Files()
        # Lock the directory because the env and state files are atomically replaced.
        directory = os.open(files.env.parent, os.O_RDONLY)
        try:
            try:
                fcntl.flock(directory, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError as error:
                raise Failed("Another upgrade or recovery is in progress.") from error
            match arguments.command:
                case "check":
                    if not check(arguments.image, arguments.keep_free):
                        raise Failed("An upgrade would not start. Nothing was changed.")
                case "run":
                    run(files, arguments.image, arguments.keep_free)
                case "finish":
                    finish(files)
                case "recover":
                    recover(files, arguments.yes)
        finally:
            os.close(directory)
    except Failed as error:
        sys.exit(str(error))
    except Interrupted as error:
        sys.exit(f"Interrupted by {error}.")


if __name__ == "__main__":
    main()
