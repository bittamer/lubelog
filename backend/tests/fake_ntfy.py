"""An ntfy server on loopback that takes messages until a test tells it not to."""

import json
import threading
from collections.abc import Callable
from contextlib import suppress
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Self


class FakeNtfy:
    def __init__(self) -> None:
        self.messages: list[dict[str, Any]] = []  # Whatever arrived, accepted or not.
        self.authorization: list[str | None] = []
        self.status = 200
        self.hang_up = False  # Take the message, then close without an answer.
        self.arrived: Callable[[], object] = lambda: None  # Called while the sender waits.
        self._port = 0
        self._server: ThreadingHTTPServer | None = None
        self.open()

    def __enter__(self) -> Self:
        return self

    def __exit__(self, *_: object) -> None:
        self.close()

    @property
    def address(self) -> str:
        return f"http://127.0.0.1:{self._port}"

    @property
    def said(self) -> list[tuple[str, str]]:
        """Each message as its title and the status it begins with."""
        return [(row["title"], row["message"].split(" · ")[0]) for row in self.messages]

    def open(self) -> None:
        fake = self

        class Handler(BaseHTTPRequestHandler):
            def do_POST(self) -> None:
                body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                assert self.path == "/"
                fake.messages.append(body)
                fake.authorization.append(self.headers["Authorization"])
                fake.arrived()
                if fake.hang_up:
                    self.close_connection = True
                    return
                with suppress(OSError):
                    self.send_response(fake.status)
                    if fake.status == 302:
                        self.send_header("Location", "http://127.0.0.1:9/")
                    self.send_header("Content-Length", "0")
                    self.end_headers()

            def log_message(self, *_: object) -> None:
                pass

        self._server = ThreadingHTTPServer(("127.0.0.1", self._port), Handler)
        self._server.daemon_threads = True
        self._port = self._server.server_address[1]
        threading.Thread(target=self._server.serve_forever, args=(0.01,), daemon=True).start()

    def close(self) -> None:
        if self._server:
            self._server.shutdown()
            self._server.server_close()
            self._server = None
