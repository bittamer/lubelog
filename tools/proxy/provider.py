"""The provider of the backend tests as a server of its own, with one person who always agrees.

It stands in for Pocket ID, which tools/pocket-id.sh exercises for real. Like Pocket ID it returns
the browser only to the registered callback.
"""

import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qsl, urlencode, urlsplit

import requests

from tests.fake_provider import FakeProvider

GARAGE = "https://garage.odometrix.test"


class Provider(FakeProvider):
    issuer = "https://id.pocket.test"  # type: ignore[assignment]

    def open(self) -> None:
        """Nothing to start. This class only answers for the server below."""


provider = Provider()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self) -> None:
        if urlsplit(self.path).path != "/authorize":
            return self._send(*provider.get(self.path))
        asked = dict(parse_qsl(urlsplit(self.path).query))
        if asked["redirect_uri"] != f"{GARAGE}/auth/callback":
            return self._send(400, {"error": "unregistered callback"})
        self.send_response(302)
        answer = urlencode(provider.approve(self.path))
        self.send_header("Location", f"{asked['redirect_uri']}?{answer}")
        self.end_headers()

    def do_POST(self) -> None:
        form = self.rfile.read(int(self.headers["Content-Length"])).decode()
        if self.path == "/token":
            return self._send(*provider.exchange(dict(parse_qsl(form))))
        # The tests ask for this one: end every session of the person, from here.
        logout = {"logout_token": provider.logout_token()}
        answer = requests.post(f"{GARAGE}/auth/backchannel-logout", data=logout, timeout=10)
        self._send(200, {"status": answer.status_code})

    def _send(self, status: int, answer: object) -> None:
        body = json.dumps(answer).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_: object) -> None:
        pass


ThreadingHTTPServer(("127.0.0.1", 9000), Handler).serve_forever()
