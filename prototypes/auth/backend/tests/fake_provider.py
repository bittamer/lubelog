"""A small OIDC provider served over loopback HTTP, able to misbehave on demand."""

import base64
import hashlib
import json
import socket
import threading
import time
import uuid
from collections.abc import Iterator
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any
from urllib.parse import parse_qs, parse_qsl, urlsplit

from joserfc import jwt
from joserfc.jwk import KeySet, RSAKey

LOGOUT_EVENT = "http://schemas.openid.net/event/backchannel-logout"


class FakeProvider:
    client_id = "odometrix-test"

    def __init__(self) -> None:
        self.key = self._new_key()
        self.claims: dict[str, Any] = {}
        self.metadata: dict[str, Any] = {}
        self.token_error: str | None = None
        self.codes: dict[str, dict[str, str]] = {}
        self.server: ThreadingHTTPServer | None = None
        self.port = 0
        self.up()

    @staticmethod
    def _new_key() -> RSAKey:
        return RSAKey.generate_key(2048, {"kid": uuid.uuid4().hex, "alg": "RS256", "use": "sig"})

    @property
    def issuer(self) -> str:
        return f"http://127.0.0.1:{self.port}"

    def rotate_key(self) -> None:
        self.key = self._new_key()

    def up(self) -> None:
        provider = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args: Any) -> None:
                pass

            def reply(self, data: Any, status: int = 200) -> None:
                payload = json.dumps(data).encode()
                self.send_response(status)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

            def do_GET(self) -> None:
                if self.path == "/.well-known/openid-configuration":
                    self.reply(provider.discovery())
                elif self.path == "/jwks":
                    self.reply(KeySet([provider.key]).as_dict(private=False))
                else:
                    self.reply({}, 404)

            def do_POST(self) -> None:
                length = int(self.headers.get("Content-Length", 0))
                self.reply(*provider.token(dict(parse_qsl(self.rfile.read(length).decode()))))

        self.server = ThreadingHTTPServer(("127.0.0.1", self.port), Handler)
        self.port = self.server.server_address[1]
        threading.Thread(target=self.server.serve_forever, args=(0.02,), daemon=True).start()

    def down(self) -> None:
        if self.server:
            self.server.shutdown()
            self.server.server_close()
            self.server = None

    @contextmanager
    def hanging(self) -> Iterator[None]:
        """Hold the port open without ever answering."""
        self.down()
        with socket.create_server(("127.0.0.1", self.port)):
            yield
        self.up()

    def discovery(self) -> dict[str, Any]:
        return {
            "issuer": self.issuer,
            "authorization_endpoint": f"{self.issuer}/authorize",
            "token_endpoint": f"{self.issuer}/token",
            "jwks_uri": f"{self.issuer}/jwks",
            "end_session_endpoint": f"{self.issuer}/end-session",
            "id_token_signing_alg_values_supported": ["RS256"],
            "token_endpoint_auth_methods_supported": ["client_secret_basic"],
            "authorization_response_iss_parameter_supported": True,
            **self.metadata,
        }

    def authorize(self, url: str) -> dict[str, str]:
        """Play the browser visit and return the callback parameters."""
        params = {key: values[0] for key, values in parse_qs(urlsplit(url).query).items()}
        code = uuid.uuid4().hex
        self.codes[code] = params
        return {"code": code, "state": params["state"], "iss": self.issuer}

    def token(self, form: dict[str, str]) -> tuple[dict[str, Any], int]:
        if self.token_error:
            return {"error": self.token_error}, 400
        request = self.codes.pop(form.get("code", ""), None)
        digest = hashlib.sha256(form.get("code_verifier", "").encode()).digest()
        challenge = base64.urlsafe_b64encode(digest).rstrip(b"=").decode()
        if request is None or challenge != request.get("code_challenge"):
            return {"error": "invalid_grant"}, 400
        now = int(time.time())
        claims = {
            "iss": self.issuer,
            "sub": "alice-subject",
            "aud": self.client_id,
            "iat": now,
            "exp": now + 300,
            "auth_time": now,
            "nonce": request["nonce"],
            "sid": "provider-session-1",
            "name": "Alice Example",
            "email": "alice@example.test",
            "groups": ["drivers"],
            **self.claims,
        }
        claims = {key: value for key, value in claims.items() if value is not None}
        return {
            "access_token": uuid.uuid4().hex,
            "token_type": "Bearer",
            "expires_in": 300,
            "id_token": self.sign(claims),
        }, 200

    def sign(self, claims: dict[str, Any], **header: str) -> str:
        return jwt.encode({"alg": "RS256", "kid": self.key.kid, **header}, claims, self.key)

    def logout_token(self, typ: str = "logout+jwt", **overrides: Any) -> str:
        now = int(time.time())
        claims = {
            "iss": self.issuer,
            "aud": self.client_id,
            "iat": now,
            "exp": now + 120,
            "jti": uuid.uuid4().hex,
            "sub": "alice-subject",
            "events": {LOGOUT_EVENT: {}},
            **overrides,
        }
        return self.sign({k: v for k, v in claims.items() if v is not None}, typ=typ)
