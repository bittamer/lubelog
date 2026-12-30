"""An S3-compatible service on loopback that keeps archives until a test makes it misbehave.

It knows only what replication uses. tools/rehearse-replication.sh runs against a real one.
"""

import base64
import hashlib
import re
import threading
from collections.abc import Callable
from dataclasses import dataclass, field
from datetime import UTC, datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Self
from urllib.parse import parse_qs, unquote, urlsplit
from xml.etree import ElementTree
from xml.sax.saxutils import escape

BUCKET, FOLDER = "synthetic-bucket-kestrel", "synthetic-prefix-heron"


class HangUp(Exception):
    """Close the connection without an answer."""


@dataclass
class Stored:
    content: bytes
    sha256: str
    modified: datetime = field(default_factory=lambda: datetime.now(UTC))


@dataclass
class Upload:
    key: str
    sha256: str
    parts: dict[int, bytes] = field(default_factory=dict)


class FakeS3:
    def __init__(self) -> None:
        self.objects: dict[str, Stored] = {}
        self.uploads: dict[str, Upload] = {}
        self.asked: list[str] = []  # What was asked for, answered or not.
        self.refuse: dict[str, tuple[int, str]] = {}  # An operation, and how it is refused.
        # Called with the operation before and after it takes effect. Either may raise HangUp.
        self.before: Callable[[str], object] = lambda _: None
        self.after: Callable[[str], object] = lambda _: None
        self._port = 0
        self._server: ThreadingHTTPServer | None = None
        self.open()

    def __enter__(self) -> Self:
        return self

    def __exit__(self, *_: object) -> None:
        self.close()

    @property
    def environ(self) -> dict[str, str]:
        return {
            "AWS_ENDPOINT_URL_S3": f"http://127.0.0.1:{self._port}",
            "AWS_DEFAULT_REGION": "synthetic-region-osprey",
            "ODOMETRIX_BACKUP_BUCKET": BUCKET,
            "ODOMETRIX_BACKUP_PREFIX": FOLDER,
            "AWS_ACCESS_KEY_ID": "SYNTHETICKEYPLOVER",
            "AWS_SECRET_ACCESS_KEY": "synthetic-secret-curlew",
        }

    @property
    def archives(self) -> dict[str, bytes]:
        return {key.removeprefix(f"{FOLDER}/"): one.content for key, one in self.objects.items()}

    def count(self, operation: str) -> int:
        return self.asked.count(operation)

    def open(self) -> None:
        fake = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def _serve(self) -> None:
                body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
                parts = urlsplit(self.path)
                query = {k: v[0] for k, v in parse_qs(parts.query, keep_blank_values=True).items()}
                _, bucket, *rest = unquote(parts.path).split("/", 2)
                key = rest[0] if rest else ""
                operation = _operation(self.command, query)
                fake.asked.append(operation)
                try:
                    fake.before(operation)
                    status, headers, answer = fake._answer(
                        operation, bucket, key, query, self.headers, body
                    )
                    fake.after(operation)
                except HangUp:
                    self.close_connection = True
                    return
                self.send_response(status)
                for name, value in headers.items():
                    self.send_header(name, value)
                if "Content-Length" not in headers:
                    self.send_header("Content-Length", str(len(answer)))
                self.end_headers()
                if self.command != "HEAD":
                    self.wfile.write(answer)

            do_GET = do_HEAD = do_PUT = do_POST = do_DELETE = _serve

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

    def _answer(
        self,
        operation: str,
        bucket: str,
        key: str,
        query: dict[str, str],
        headers: Any,
        body: bytes,
    ) -> tuple[int, dict[str, str], bytes]:
        signed = f"AWS4-HMAC-SHA256 Credential={self.environ['AWS_ACCESS_KEY_ID']}/"
        assert headers["Authorization"].startswith(signed)
        assert self.environ["AWS_SECRET_ACCESS_KEY"] not in str(headers)
        if operation in self.refuse:
            return _refusal(*self.refuse[operation])
        if bucket != BUCKET:
            return _refusal(404, "NoSuchBucket")
        upload = self.uploads.get(query.get("uploadId", ""))
        if "uploadId" in query and (upload is None or upload.key != key):
            return _refusal(404, "NoSuchUpload")
        match operation:
            case "find" | "read":
                return self._object(operation, key, headers)
            case "list":
                rows = "".join(
                    f"<Contents><Key>{escape(name)}</Key><Size>{len(one.content)}</Size>"
                    f"<LastModified>{one.modified:%Y-%m-%dT%H:%M:%S.000Z}</LastModified></Contents>"
                    for name, one in sorted(self.objects.items())
                    if name.startswith(query["prefix"])
                )
                return _xml("ListBucketResult", f"<IsTruncated>false</IsTruncated>{rows}")
            case "uploads":
                rows = "".join(
                    f"<Upload><Key>{escape(one.key)}</Key><UploadId>{name}</UploadId></Upload>"
                    for name, one in self.uploads.items()
                    if one.key.startswith(query["prefix"])
                )
                return _xml("ListMultipartUploadsResult", rows)
            case "begin":
                name = f"upload-{len(self.asked)}"
                self.uploads[name] = Upload(key, headers["x-amz-meta-sha256"])
                return _xml("InitiateMultipartUploadResult", f"<UploadId>{name}</UploadId>")
        assert upload is not None
        match operation:
            case "send":
                md5 = base64.b64encode(hashlib.md5(body).digest()).decode()
                if headers["Content-MD5"] != md5:
                    return _refusal(400, "BadDigest")
                upload.parts[int(query["partNumber"])] = body
                return 200, {"ETag": _etag(body)}, b""
            case "parts":
                rows = "".join(
                    f"<Part><PartNumber>{number}</PartNumber><ETag>{_etag(part)}</ETag>"
                    f"<Size>{len(part)}</Size></Part>"
                    for number, part in sorted(upload.parts.items())
                )
                return _xml("ListPartsResult", f"<IsTruncated>false</IsTruncated>{rows}")
            case "finish":
                named = [
                    (int(part.findtext("{*}PartNumber") or 0), part.findtext("{*}ETag"))
                    for part in ElementTree.fromstring(body)
                ]
                if named != [(n, _etag(part)) for n, part in sorted(upload.parts.items())]:
                    return _refusal(400, "InvalidPart")
                content = b"".join(part for _, part in sorted(upload.parts.items()))
                self.objects[key] = Stored(content, upload.sha256)
                del self.uploads[query["uploadId"]]
                return _xml("CompleteMultipartUploadResult", "<ETag>whole</ETag>")
            case "abandon":
                del self.uploads[query["uploadId"]]
                return 204, {}, b""
        raise AssertionError(operation)

    def _object(self, operation: str, key: str, headers: Any) -> tuple[int, dict[str, str], bytes]:
        if (one := self.objects.get(key)) is None:
            return _refusal(404, "NoSuchKey")
        about = {
            "Last-Modified": one.modified.strftime("%a, %d %b %Y %H:%M:%S GMT"),
            "ETag": _etag(one.content),
            "x-amz-meta-sha256": one.sha256,
        }
        if operation == "find":
            return 200, {**about, "Content-Length": str(len(one.content))}, b""
        asked = re.fullmatch(r"bytes=(\d+)-(\d+)", headers["Range"])
        assert asked
        start, end = int(asked[1]), int(asked[2])
        if start >= len(one.content):
            return _refusal(416, "InvalidRange")
        return 206, about, one.content[start : end + 1]


def _operation(method: str, query: dict[str, str]) -> str:
    if "uploads" in query:
        return "begin" if method == "POST" else "uploads"
    if "uploadId" in query:
        return {"PUT": "send", "GET": "parts", "POST": "finish", "DELETE": "abandon"}[method]
    if "list-type" in query:
        return "list"
    return {"HEAD": "find", "GET": "read"}[method]


def _etag(content: bytes) -> str:
    return f'"{hashlib.md5(content).hexdigest()}"'


def _refusal(status: int, code: str) -> tuple[int, dict[str, str], bytes]:
    """Real services quote the bucket and the key in their messages."""
    message = f"{code} for {BUCKET} at {FOLDER}"
    body = f"<Error><Code>{code}</Code><Message>{message}</Message></Error>"
    return status, {"Content-Type": "application/xml"}, body.encode()


def _xml(name: str, inside: str) -> tuple[int, dict[str, str], bytes]:
    body = f'<{name} xmlns="http://s3.amazonaws.com/doc/2006-03-01/">{inside}</{name}>'
    return 200, {"Content-Type": "application/xml"}, body.encode()
