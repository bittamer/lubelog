"""An OIDC provider on loopback that answers correctly until a test tells it not to."""

import base64
import hashlib
import json
import threading
import time
import uuid
from contextlib import suppress
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Self
from urllib.parse import parse_qsl, urlsplit

from joserfc import jwt
from joserfc.jwk import KeySet, RSAKey

LOGOUT_EVENT = "http://schemas.openid.net/event/backchannel-logout"
Answer = tuple[int, Any]


def without_none(values: dict[str, Any]) -> dict[str, Any]:
    return {name: value for name, value in values.items() if value is not None}


class FakeProvider:
    client_id = "odometrix-tests"

    def __init__(self) -> None:
        self.key = self.new_key()
        self.metadata: dict[str, Any] = {}  # Overrides. None removes an entry.
        self.userinfo: dict[str, Any] = {}
        self.token_answer: Answer | None = None
        self.delay = 0.0
        self.requests: list[str] = []
        self._codes: dict[str, tuple[dict[str, str], dict[str, Any]]] = {}
        self._lock = threading.Lock()
        self._server: ThreadingHTTPServer | None = None
        self._port = 0
        self.open()

    def __enter__(self) -> Self:
        return self

    def __exit__(self, *_: object) -> None:
        self.close()

    @property
    def issuer(self) -> str:
        return f"http://127.0.0.1:{self._port}"

    @staticmethod
    def new_key() -> RSAKey:
        return RSAKey.generate_key(2048, {"kid": uuid.uuid4().hex, "use": "sig"})

    def open(self) -> None:
        provider = self

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self) -> None:
                self._send(provider.get(self.path))

            def do_POST(self) -> None:
                form = self.rfile.read(int(self.headers["Content-Length"])).decode()
                self._send(provider.exchange(dict(parse_qsl(form))))

            def _send(self, answer: Answer) -> None:
                time.sleep(provider.delay)
                body = json.dumps(answer[1]).encode()
                self.send_response(answer[0])
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                with suppress(OSError):  # The app may have stopped waiting.
                    self.wfile.write(body)

            def log_message(self, *_: object) -> None:
                pass

        self._server = ThreadingHTTPServer(("127.0.0.1", self._port), Handler)
        self._server.daemon_threads = True
        self._port = self._server.server_port
        threading.Thread(target=self._server.serve_forever, args=(0.02,), daemon=True).start()

    def close(self) -> None:
        if self._server:
            self._server.shutdown()
            self._server.server_close()
            self._server = None

    def get(self, path: str) -> Answer:
        self.requests.append(path)
        match path:
            case "/.well-known/openid-configuration":
                return 200, without_none(
                    {
                        "issuer": self.issuer,
                        "authorization_endpoint": f"{self.issuer}/authorize",
                        "token_endpoint": f"{self.issuer}/token",
                        "jwks_uri": f"{self.issuer}/jwks",
                        "end_session_endpoint": f"{self.issuer}/end-session",
                        "id_token_signing_alg_values_supported": ["RS256"],
                        "authorization_response_iss_parameter_supported": True,
                        **self.metadata,
                    }
                )
            case "/jwks":
                return 200, KeySet([self.key]).as_dict(private=False)
            case "/userinfo":
                return 200, self.userinfo
        return 404, {}

    def approve(self, url: str, **claims: Any) -> dict[str, str]:
        """The person agrees. A claim of None is left out of the ID token."""
        asked = dict(parse_qsl(urlsplit(url).query))
        code = uuid.uuid4().hex
        self._codes[code] = asked, claims
        return {"code": code, "state": asked["state"], "iss": self.issuer}

    def refuse(self, url: str, error: str = "access_denied") -> dict[str, str]:
        asked = dict(parse_qsl(urlsplit(url).query))
        return {"error": error, "state": asked["state"], "iss": self.issuer}

    def exchange(self, form: dict[str, str]) -> Answer:
        self.requests.append("/token")
        if self.token_answer:
            return self.token_answer
        with self._lock:
            asked, claims = self._codes.pop(form.get("code", ""), ({}, {}))
        digest = hashlib.sha256(form.get("code_verifier", "").encode()).digest()
        challenge = base64.urlsafe_b64encode(digest).rstrip(b"=").decode()
        if not asked or asked["code_challenge"] != challenge:
            return 400, {"error": "invalid_grant"}
        if form.get("redirect_uri") != asked["redirect_uri"]:
            return 400, {"error": "invalid_grant"}
        now = int(time.time())
        id_token = self.sign(
            {
                "iss": self.issuer,
                "sub": "subject-sari",
                "aud": self.client_id,
                "iat": now,
                "exp": now + 300,
                "nonce": asked["nonce"],
                "auth_time": now,
                "sid": "provider-session",
                "preferred_username": "sari",
                "name": "Sari Wulandari",
                "email": "sari@example.test",
                **claims,
            }
        )
        return 200, {"access_token": uuid.uuid4().hex, "token_type": "Bearer", "id_token": id_token}

    def sign(self, claims: dict[str, Any], key: RSAKey | None = None) -> str:
        header = {"alg": "RS256", "kid": self.key.kid}
        return jwt.encode(header, without_none(claims), key or self.key)

    def logout_token(self, key: RSAKey | None = None, **claims: Any) -> str:
        now = int(time.time())
        standard = {
            "iss": self.issuer,
            "sub": "subject-sari",
            "aud": self.client_id,
            "iat": now,
            "exp": now + 120,
            "jti": uuid.uuid4().hex,
            "events": {LOGOUT_EVENT: {}},
        }
        return self.sign({**standard, **claims}, key)
