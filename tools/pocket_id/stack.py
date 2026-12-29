"""One isolated Pocket ID v3 and one Odometrix on loopback, with throwaway data and secrets."""

import os
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any, Self

import psycopg
import requests

ROOT = Path(__file__).resolve().parents[2]
BACKEND = ROOT / "backend"
# v3.5.0. The digest pins the exact image that was tested.
IMAGE = (
    "ghcr.io/pocket-id/pocket-id"
    "@sha256:020da8d8b8c851c068fde0aa57940dd4cf85570d0970288fe6b838870b54b72b"
)
GROUP = "drivers"


def free_port(kind: int = socket.SOCK_STREAM) -> int:
    with socket.socket(socket.AF_INET, kind) as probe:
        probe.bind(("127.0.0.1", 0))
        port: int = probe.getsockname()[1]
        return port


def wait_for(url: str, seconds: float = 30) -> None:
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        try:
            if requests.get(url, timeout=1).ok:
                return
        except requests.RequestException:
            pass
        time.sleep(0.1)
    raise RuntimeError(f"{url} did not become ready")


def docker(*args: str, check: bool = True) -> None:
    subprocess.run(["docker", *args], check=check, capture_output=True, text=True)


class PocketId:
    def __init__(self, directory: Path, app_url: str) -> None:
        self.port = free_port()
        self.url = f"http://id.localhost:{self.port}"
        self.app_url = app_url
        self.name = f"odometrix-pocket-id-{secrets.token_hex(4)}"
        self.people: dict[str, str] = {}
        self._local = f"http://127.0.0.1:{self.port}"
        self._api_key = secrets.token_urlsafe(32)
        self._data = directory / "pocket-id"
        self._data.mkdir()
        self._env = directory / "pocket-id.env"
        self._env.touch(mode=0o600)
        settings = {
            "APP_URL": self.url,
            "ENCRYPTION_KEY": secrets.token_urlsafe(32),
            "STATIC_API_KEY": self._api_key,
            "HOST": "127.0.0.1",
            "PORT": self.port,
            "CLUSTER_ADDRESS": "127.0.0.1",
            "CLUSTER_PORT": free_port(socket.SOCK_DGRAM),
            "TRUST_PROXY": "false",
            # Contact nothing outside this computer.
            "ANALYTICS_DISABLED": "true",
            "VERSION_CHECK_DISABLED": "true",
            "ICON_LIBRARY_URL": "disabled",
            "FIDO_MDS_URL": "disabled",
            "FIDO_CMDS_URL": "disabled",
            # The tests sign in far more often than a person does.
            "DISABLE_RATE_LIMITING": "true",
        }
        self._env.write_text("\n".join(f"{name}={value}" for name, value in settings.items()))

    def start(self) -> None:
        user = f"{os.getuid()}:{os.getgid()}"
        docker(
            "run",
            "--detach",
            f"--name={self.name}",
            "--network=host",
            "--add-host=app.localhost:127.0.0.1",
            "--read-only",
            "--cap-drop=ALL",
            "--security-opt=no-new-privileges",
            f"--user={user}",
            f"--env-file={self._env}",
            f"--volume={self._data}:/app/data",
            f"--tmpfs=/app/cache:uid={os.getuid()},gid={os.getgid()}",
            "--tmpfs=/tmp",
            IMAGE,
        )
        wait_for(f"{self._local}/.well-known/openid-configuration")

    def stop(self) -> None:
        # A clean stop. After a kill, Pocket ID waits up to 90 seconds for its old lease.
        docker("stop", "--time=10", self.name, check=False)
        docker("rm", "--force", self.name, check=False)

    def api(self, method: str, path: str, data: Any = None) -> Any:
        response = requests.request(
            method,
            f"{self._local}/api/admin{path}",
            json=data,
            headers={"X-API-Key": self._api_key},
            timeout=10,
        )
        if not response.ok:
            raise RuntimeError(f"{method} {path}: {response.status_code} {response.text}")
        return response.json() if response.content else None

    def register_app(self) -> dict[str, str]:
        """Create the client as docs/pocket-id.md describes. Return the app's settings."""
        client = {
            "name": "Odometrix",
            "callbackURLs": [f"{self.app_url}/auth/callback"],
            "logoutCallbackURLs": [f"{self.app_url}/signed-out"],
            "backchannelLogoutURL": f"{self.app_url}/auth/backchannel-logout",
            "isPublic": False,
            "pkceEnabled": True,
            "isGroupRestricted": False,
            "credentials": {},
        }
        created = self.api("POST", "/clients", client)
        secret = (created.get("createdSecret") or {}).get("secret")
        if not secret:
            secret = self.api("POST", f"/clients/{created['id']}/secrets", {})["secret"]
        group = {"friendlyName": GROUP.capitalize(), "name": GROUP}
        self._group = self.api("POST", "/user-groups", group)["id"]
        return {
            "ODX_OIDC_ISSUER": self.url,
            "ODX_OIDC_CLIENT_ID": created["id"],
            "ODX_OIDC_CLIENT_SECRET": secret,
        }

    def add_person(self, name: str) -> str:
        self.people[name] = self.api("POST", "/users", self._profile(name))["id"]
        return self.people[name]

    def change_person(self, name: str, **changes: Any) -> None:
        self.api("PUT", f"/users/{self.people[name]}", {**self._profile(name), **changes})

    def set_group(self, *names: str) -> None:
        members = {"userIds": [self.people[name] for name in names]}
        self.api("PUT", f"/user-groups/{self._group}/users", members)

    def end_sessions(self, name: str) -> None:
        self.api("DELETE", f"/users/{self.people[name]}/sessions")

    def login_link(self, name: str) -> str:
        path = f"/users/{self.people[name]}/one-time-access-token"
        return f"{self.url}/lc/{self.api('POST', path, {'ttl': '15m'})['token']}"

    @staticmethod
    def _profile(name: str) -> dict[str, Any]:
        return {
            "username": name,
            "email": f"{name}@example.test",
            "emailVerified": True,
            "firstName": name.capitalize(),
            "lastName": "Example",
            "displayName": f"{name.capitalize()} Example",
        }


class App:
    """The production settings under gunicorn, with two processes and PostgreSQL."""

    def __init__(self, directory: Path) -> None:
        self.port = free_port()
        self.url = f"http://app.localhost:{self.port}"
        self.log = directory / "app.log"
        self._process: subprocess.Popen[bytes] | None = None
        self._database = f"pocket_id_{secrets.token_hex(4)}"
        with self._connect("postgres") as connection:
            connection.execute(f'CREATE DATABASE "{self._database}"')
        self.env = {
            **os.environ,
            "ODX_SECRET_KEY": secrets.token_urlsafe(48),
            "ODX_PUBLIC_ORIGIN": self.url,
            "ODX_DB_NAME": self._database,
            "ODX_AUTH_MODE": "oidc",
        }

    def _connect(self, database: str) -> psycopg.Connection[Any]:
        return psycopg.connect(
            host=os.environ["ODX_DB_HOST"],
            port=os.environ["ODX_DB_PORT"],
            user="odometrix",
            password=os.environ["ODX_DB_PASSWORD"],
            dbname=database,
            autocommit=True,
        )

    def count(self, table: str) -> int:
        with self._connect(self._database) as connection:
            row = connection.execute(f'SELECT count(*) FROM "{table}"').fetchone()
        assert row
        return int(row[0])

    def execute(self, statement: str, *values: str) -> None:
        with self._connect(self._database) as connection:
            connection.execute(statement, values)

    def manage(self, *args: str) -> str:
        return subprocess.run(
            [sys.executable, "manage.py", *args],
            cwd=BACKEND,
            env=self.env,
            check=True,
            capture_output=True,
            text=True,
        ).stdout

    def start(self, **overrides: str) -> None:
        command = [sys.executable, "-m", "gunicorn", "config.wsgi", "--no-control-socket"]
        command += [f"--bind=127.0.0.1:{self.port}", "--workers=2", "--threads=4"]
        with self.log.open("ab") as log:
            env = {**self.env, **overrides}
            self._process = subprocess.Popen(command, cwd=BACKEND, env=env, stdout=log, stderr=log)
        try:
            wait_for(f"{self.url}/api/v1/health/")
        except RuntimeError as error:
            raise RuntimeError(self.log.read_text()[-2000:]) from error

    def stop(self) -> None:
        if self._process:
            self._process.terminate()
            self._process.wait(15)
            self._process = None

    def restart(self, **overrides: str) -> None:
        self.stop()
        self.start(**overrides)


class Stack:
    def __enter__(self) -> Self:
        if not (ROOT / "frontend/build/web/index.html").is_file():
            raise RuntimeError("Build the web app first: tools/build-web.sh")
        self._directory = Path(tempfile.mkdtemp(prefix="odometrix-pocket-id-"))
        self.app = App(self._directory)
        self.pocket_id = PocketId(self._directory, self.app.url)
        try:
            self.pocket_id.start()
            self.app.env |= self.pocket_id.register_app()
            self.app.manage("migrate", "--verbosity=0")
            self.app.start()
        except BaseException:
            self.__exit__()
            raise
        return self

    def __exit__(self, *_: object) -> None:
        self.app.stop()
        self.pocket_id.stop()
        shutil.rmtree(self._directory)
