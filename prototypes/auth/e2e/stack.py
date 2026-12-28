"""Run an isolated Pocket ID v3 and the prototype on loopback with throwaway data and secrets.

Every credential is random, lives in a private temporary directory and is removed on exit.
Run this file directly for a stack to click through.
"""

import os
import secrets
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

import requests

ROOT = Path(__file__).resolve().parent.parent
BACKEND = ROOT / "backend"
# v3.5.0. The digest pins the exact image that was tested.
IMAGE = (
    "ghcr.io/pocket-id/pocket-id"
    "@sha256:020da8d8b8c851c068fde0aa57940dd4cf85570d0970288fe6b838870b54b72b"
)

PROXY_IMAGE = "nginx@sha256:47928bf67eb62a1863cb08d9ecb52d3e704304ba614eaee17884204677702951"


def docker(*args: str, check: bool = True) -> None:
    subprocess.run(["docker", *args], check=check, capture_output=True, text=True)


def free_port(kind: int = socket.SOCK_STREAM) -> int:
    with socket.socket(socket.AF_INET, kind) as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


def wait_for(url: str, process: subprocess.Popen[bytes] | None = None) -> None:
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        if process and process.poll() is not None:
            break
        try:
            if requests.get(url, timeout=1).status_code < 500:
                return
        except requests.RequestException:
            pass
        time.sleep(0.1)
    raise RuntimeError(f"{url} did not become ready")


class PocketID:
    def __init__(self, directory: Path, url: str, port: int, app_url: str):
        self.directory = directory
        self.port = port
        self.cluster_port = free_port(socket.SOCK_DGRAM)
        self.name = f"odx-auth-proto-{secrets.token_hex(4)}"
        self.url = url
        self.app_url = app_url
        self._api_key = secrets.token_urlsafe(32)
        self._env = directory / "pocket-id.env"
        self._env.touch(mode=0o600)
        self._env.write_text(
            "\n".join(
                [
                    f"APP_URL={self.url}",
                    f"ENCRYPTION_KEY={secrets.token_urlsafe(32)}",
                    f"STATIC_API_KEY={self._api_key}",
                    "HOST=127.0.0.1",
                    f"TRUST_PROXY={'127.0.0.1' if url.startswith('https') else 'false'}",
                    f"PORT={self.port}",
                    "CLUSTER_ADDRESS=127.0.0.1",
                    f"CLUSTER_PORT={self.cluster_port}",
                    # Keep the instance from contacting anything outside this machine.
                    "ANALYTICS_DISABLED=true",
                    "VERSION_CHECK_DISABLED=true",
                    "ICON_LIBRARY_URL=disabled",
                    "FIDO_MDS_URL=disabled",
                    "FIDO_CMDS_URL=disabled",
                    # The suite signs in far more often than a person does.
                    "DISABLE_RATE_LIMITING=true",
                ]
            )
        )
        (directory / "pocket-id-data").mkdir()

    def _run_args(self) -> list[str]:
        user = f"{os.getuid()}:{os.getgid()}"
        return [
            "--network=host",
            "--add-host=app.localhost:127.0.0.1",
            "--read-only",
            "--cap-drop=ALL",
            "--security-opt=no-new-privileges",
            f"--user={user}",
            f"--env-file={self._env}",
            # Lets back-channel logout trust the throwaway authority in TLS mode.
            f"--volume={self.directory}/ca.pem:/ca.pem:ro",
            "--env=SSL_CERT_FILE=/ca.pem",
            f"--volume={self.directory / 'pocket-id-data'}:/app/data",
            f"--tmpfs=/app/cache:uid={os.getuid()},gid={os.getgid()}",
            "--tmpfs=/tmp",
        ]

    def start(self) -> None:
        docker("run", "--detach", f"--name={self.name}", *self._run_args(), IMAGE)
        wait_for(f"http://127.0.0.1:{self.port}/.well-known/openid-configuration")

    def stop(self) -> None:
        """Stop cleanly. After a kill, Pocket ID v3 waits up to 90 seconds for its old lease."""
        docker("stop", "--time=10", self.name, check=False)
        docker("rm", "--force", self.name, check=False)

    def freeze(self, frozen: bool) -> None:
        """Keep the port open without answering, the way an overloaded or starting server looks."""
        docker("pause" if frozen else "unpause", self.name)

    def rotate_keys(self) -> None:
        """Rotate the signing key offline with Pocket ID's own command, then start again."""
        self.stop()
        command = ["/app/pocket-id", "key-rotate", "--yes", "--discard-old-keys"]
        docker("run", "--rm", *self._run_args(), IMAGE, *command)
        self.start()

    def api(self, method: str, path: str, data: Any = None) -> Any:
        response = requests.request(
            method,
            f"http://127.0.0.1:{self.port}/api{path}",
            json=data,
            headers={"X-API-Key": self._api_key},
            timeout=10,
        )
        if not response.ok:
            raise RuntimeError(f"{method} {path}: {response.status_code} {response.text}")
        return response.json() if response.content else None

    def seed(self) -> dict[str, str]:
        """Create synthetic people, a group and the client. Return the client credentials."""
        self.users: dict[str, str] = {}
        self.add_person("alice")
        self.add_person("bob")
        group = {"friendlyName": "Drivers", "name": "drivers"}
        self.group = self.api("POST", "/admin/user-groups", group)["id"]
        self.api(
            "PUT", f"/admin/user-groups/{self.group}/users", {"userIds": [self.users["alice"]]}
        )
        self.client = {
            "name": "Odometrix prototype",
            "callbackURLs": [f"{self.app_url}/auth/callback"],
            "logoutCallbackURLs": [f"{self.app_url}/signed-out"],
            "backchannelLogoutURL": f"{self.app_url}/auth/backchannel-logout",
            "isPublic": False,
            "pkceEnabled": True,
            "isGroupRestricted": False,
            "credentials": {},
        }
        created = self.api("POST", "/admin/clients", self.client)
        self.client_id = created["id"]
        secret = (created.get("createdSecret") or {}).get("secret")
        if not secret:
            secret = self.api("POST", f"/admin/clients/{self.client_id}/secrets", {})["secret"]
        return {"ODX_OIDC_CLIENT_ID": self.client_id, "ODX_OIDC_CLIENT_SECRET": secret}

    def add_person(self, name: str) -> None:
        profile = {
            "username": name,
            "email": f"{name}@example.test",
            "emailVerified": True,
            "firstName": name.capitalize(),
            "lastName": "Example",
            "displayName": f"{name.capitalize()} Example",
        }
        self.users[name] = self.api("POST", "/admin/users", profile)["id"]

    def set_group(self, names: list[str]) -> None:
        members = {"userIds": [self.users[name] for name in names]}
        self.api("PUT", f"/admin/user-groups/{self.group}/users", members)

    def restrict_to_group(self, restricted: bool) -> None:
        self.api(
            "PUT",
            f"/admin/clients/{self.client_id}",
            {**self.client, "isGroupRestricted": restricted},
        )
        groups = {"userGroupIds": [self.group] if restricted else []}
        self.api("PUT", f"/admin/clients/{self.client_id}/allowed-user-groups", groups)

    def login_code_url(self, user: str) -> str:
        path = f"/admin/users/{self.users[user]}/one-time-access-token"
        return f"{self.url}/lc/{self.api('POST', path, {'ttl': '15m'})['token']}"


class App:
    def __init__(self, directory: Path, url: str, port: int):
        self.directory = directory
        self.port = port
        self.url = url
        self.process: subprocess.Popen[bytes] | None = None
        self.log = directory / "app.log"
        self.env = {
            **os.environ,
            "ODX_SECRET_KEY": secrets.token_urlsafe(48),
            "ODX_PUBLIC_ORIGIN": self.url,
            "ODX_SQLITE_PATH": str(directory / "app.sqlite3"),
            "PYTHONDONTWRITEBYTECODE": "1",
        }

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
        # Two processes prove that sign-in state and sessions do not live in memory.
        command = [sys.executable, "-m", "gunicorn", "config.wsgi", "--no-control-socket"]
        command += [f"--bind=127.0.0.1:{self.port}", "--workers=2", "--threads=4"]
        with self.log.open("ab") as log:
            self.process = subprocess.Popen(
                command,
                cwd=BACKEND,
                env={**self.env, **overrides},
                stdout=log,
                stderr=log,
            )
        try:
            wait_for(f"http://app.localhost:{self.port}/api/v1/auth/session", self.process)
        except RuntimeError as error:
            raise RuntimeError(self.log.read_text()[-2000:]) from error

    def stop(self) -> None:
        if self.process:
            self.process.terminate()
            self.process.wait(15)
            self.process = None

    def restart(self, **overrides: str) -> None:
        self.stop()
        self.start(**overrides)


class TlsProxy:
    """Terminates TLS in front of both services, like the proxy in docs/deployment.md."""

    def __init__(self, directory: Path, upstreams: dict[str, tuple[int, int]]):
        self.directory = directory
        self.name = f"odx-auth-proto-tls-{secrets.token_hex(4)}"
        servers = "".join(
            f"""
            server {{
              listen 127.0.0.1:{public} ssl;
              server_name {host};
              ssl_certificate /etc/nginx/tls/leaf.pem;
              ssl_certificate_key /etc/nginx/tls/leaf.key;
              location / {{
                proxy_pass http://127.0.0.1:{private};
                proxy_set_header Host $http_host;
                proxy_set_header X-Forwarded-Proto https;
                proxy_set_header X-Forwarded-For $remote_addr;
                proxy_buffer_size 16k;
                proxy_buffers 4 16k;
              }}
            }}"""
            for host, (public, private) in upstreams.items()
        )
        tls = directory / "tls"
        tls.mkdir()
        (tls / "nginx.conf").write_text(
            f"pid /tmp/nginx.pid; events {{}} http {{ access_log off; {servers} }}"
        )
        names = ",".join(f"DNS:{host}" for host in upstreams)
        self._openssl(
            "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2",
            "-subj", "/CN=Odometrix throwaway authority",
            "-addext", "keyUsage=critical,keyCertSign",  # Python 3.13 requires it.
            "-keyout", str(tls / "ca.key"), "-out", str(directory / "ca.pem"),
        )  # fmt: skip
        self._openssl(
            "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2",
            "-subj", "/CN=app.localhost", "-addext", f"subjectAltName={names}",
            "-addext", "basicConstraints=critical,CA:FALSE",
            "-CA", str(directory / "ca.pem"), "-CAkey", str(tls / "ca.key"),
            "-keyout", str(tls / "leaf.key"), "-out", str(tls / "leaf.pem"),
        )  # fmt: skip

    @staticmethod
    def _openssl(*args: str) -> None:
        subprocess.run(["openssl", *args], check=True, capture_output=True)

    def start(self) -> None:
        docker(
            "run", "--detach", f"--name={self.name}", "--network=host", "--read-only",
            "--cap-drop=ALL", "--security-opt=no-new-privileges", "--tmpfs=/tmp",
            f"--tmpfs=/var/cache/nginx:uid={os.getuid()}", f"--user={os.getuid()}:{os.getgid()}",
            f"--volume={self.directory / 'tls'}:/etc/nginx/tls:ro", "--entrypoint=nginx",
            PROXY_IMAGE, "-c", "/etc/nginx/tls/nginx.conf", "-g", "daemon off;",
        )  # fmt: skip

    def stop(self) -> None:
        docker("rm", "--force", self.name, check=False)


class Stack:
    def __init__(self, tls: bool = False) -> None:
        if not (ROOT / "frontend" / "build" / "web" / "index.html").is_file():
            raise RuntimeError("Build the Flutter client first. See README.md.")
        self.directory = Path(tempfile.mkdtemp(prefix="odx-auth-"))
        app_port, id_port = free_port(), free_port()
        app_url, id_url = f"http://app.localhost:{app_port}", f"http://id.localhost:{id_port}"
        self.proxy: TlsProxy | None = None
        if tls:
            app_tls, id_tls = free_port(), free_port()
            app_url, id_url = f"https://app.localhost:{app_tls}", f"https://id.localhost:{id_tls}"
            self.proxy = TlsProxy(
                self.directory,
                {"app.localhost": (app_tls, app_port), "id.localhost": (id_tls, id_port)},
            )
        else:
            (self.directory / "ca.pem").touch()
        self.pocket_id = PocketID(self.directory, id_url, id_port, app_url)
        self.app = App(self.directory, app_url, app_port)
        if tls:
            self.app.env["REQUESTS_CA_BUNDLE"] = str(self.directory / "ca.pem")

    def __enter__(self) -> "Stack":
        try:
            if self.proxy:
                self.proxy.start()
            self.pocket_id.start()
            self.app.env["ODX_OIDC_ISSUER"] = self.pocket_id.url
            self.app.env.update(self.pocket_id.seed())
            self.app.manage("migrate", "--verbosity=0")
            self.app.start()
        except BaseException:
            self.__exit__()
            raise
        return self

    def __exit__(self, *_: object) -> None:
        self.app.stop()
        self.pocket_id.stop()
        if self.proxy:
            self.proxy.stop()
        shutil.rmtree(self.directory, ignore_errors=True)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    with Stack() as stack:
        print(f"App: {stack.app.url}")
        for person in stack.pocket_id.users:
            print(f"Login code for {person}: {stack.pocket_id.login_code_url(person)}")
        print("Press Ctrl+C to stop and delete everything.", flush=True)
        try:
            signal.pause()
        except KeyboardInterrupt:
            pass
