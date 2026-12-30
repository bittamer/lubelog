"""Archives at an S3-compatible destination, such as IDrive e2.

Where that is and what opens it comes from the environment of the process that needs it. No error,
log line, page or database row may name the address, the bucket, the prefix or a credential.
Every problem therefore leaves here as a RemoteError with a text of our own. See
docs/adr/0045-replication.md.
"""

import base64
import hashlib
import os
import re
from collections.abc import Iterator, Mapping
from contextlib import contextmanager
from dataclasses import dataclass
from datetime import datetime
from typing import Any

import boto3
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError

from config import env

REQUIRED = (
    "AWS_ENDPOINT_URL_S3",
    "AWS_DEFAULT_REGION",
    "ODOMETRIX_BACKUP_BUCKET",
    "AWS_ACCESS_KEY_ID",
    "AWS_SECRET_ACCESS_KEY",
)
PREFIX = "ODOMETRIX_BACKUP_PREFIX"
_CODE = re.compile(r"[A-Za-z0-9]{1,64}")
_ABSENT = {"404", "NotFound", "NoSuchKey", "NoSuchUpload"}  # But not NoSuchBucket.
_SHA256 = "sha256"


class RemoteError(Exception):
    """The destination did not do what was asked. The message names no part of it."""


class NotThere(RemoteError):
    """The archive or the unfinished upload does not exist."""


@dataclass(frozen=True)
class Found:
    """What the destination says about one archive."""

    name: str
    bytes: int
    modified_at: datetime
    sha256: str = ""  # As noted by whoever sent it. A listing does not say.


@contextmanager
def _asking() -> Iterator[None]:
    """The library's own messages quote addresses, so only the kind of a problem gets out."""
    try:
        yield
    except ClientError as error:
        code = str(error.response.get("Error", {}).get("Code", ""))
        status = error.response.get("ResponseMetadata", {}).get("HTTPStatusCode")
        said = f"{code if _CODE.fullmatch(code) else 'Refused'} (HTTP {status})"
        raise (NotThere if code in _ABSENT else RemoteError)(said) from None
    except (BotoCoreError, OSError) as error:
        raise RemoteError(type(error).__name__) from None


class Destination:
    def __init__(self, environ: Mapping[str, str] = os.environ) -> None:
        if missing := [name for name in REQUIRED if not environ.get(name)]:
            raise RemoteError(f"Not set: {', '.join(missing)}. See docs/local-setup.md.")
        try:
            endpoint = env.origin(environ["AWS_ENDPOINT_URL_S3"])
        except ValueError as error:
            raise RemoteError(f"AWS_ENDPOINT_URL_S3 {error}") from None
        self._bucket = environ["ODOMETRIX_BACKUP_BUCKET"]
        folder = environ.get(PREFIX, "").strip("/")
        self._folder = f"{folder}/" if folder else ""
        with _asking():
            self._s3: Any = boto3.session.Session().client(
                "s3",
                endpoint_url=endpoint,
                region_name=environ["AWS_DEFAULT_REGION"],
                aws_access_key_id=environ["AWS_ACCESS_KEY_ID"],
                aws_secret_access_key=environ["AWS_SECRET_ACCESS_KEY"],
                config=Config(
                    signature_version="s3v4",
                    s3={"addressing_style": "path"},
                    connect_timeout=10,
                    read_timeout=60,
                    # The job itself tries again, later and later.
                    retries={"mode": "standard", "total_max_attempts": 2},
                    # Not every S3-compatible service knows the newer checksums. Content-MD5 and
                    # reading everything back do their work.
                    request_checksum_calculation="when_required",
                    response_checksum_validation="when_required",
                ),
            )

    def find(self, name: str) -> Found | None:
        try:
            with _asking():
                head = self._s3.head_object(**self._at(name))
        except NotThere:
            return None
        noted = head.get("Metadata", {}).get(_SHA256, "")
        return Found(name, head["ContentLength"], head["LastModified"], noted)

    def archives(self) -> list[Found]:
        """Every archive under the prefix, by name."""
        found = []
        with _asking():
            pages = self._s3.get_paginator("list_objects_v2").paginate(
                Bucket=self._bucket, Prefix=self._folder
            )
            for page in pages:
                for entry in page.get("Contents", ()):
                    name = entry["Key"].removeprefix(self._folder)
                    if "/" not in name and name.endswith(".tar.gz"):
                        found.append(Found(name, entry["Size"], entry["LastModified"]))
        return sorted(found, key=lambda archive: archive.name)

    def read(self, name: str, start: int, length: int) -> bytes:
        with _asking():
            answer = self._s3.get_object(
                **self._at(name), Range=f"bytes={start}-{start + length - 1}"
            )
            content: bytes = answer["Body"].read()
        if len(content) != length:
            raise RemoteError("The destination sent another number of bytes than asked for.")
        return content

    # An archive appears under its name only when its last part has arrived.

    def begin(self, name: str, sha256: str) -> str:
        """Start an upload, and give up earlier ones of the same archive that nobody remembers."""
        self._abandon_forgotten(name)
        with _asking():
            answer = self._s3.create_multipart_upload(
                **self._at(name), ContentType="application/gzip", Metadata={_SHA256: sha256}
            )
        return str(answer["UploadId"])

    def parts(self, name: str, upload: str) -> dict[int, tuple[str, int]]:
        """ETag and size of each part that has arrived."""
        with _asking():
            pages = self._s3.get_paginator("list_parts").paginate(**self._at(name), UploadId=upload)
            return {
                part["PartNumber"]: (part["ETag"], part["Size"])
                for page in pages
                for part in page.get("Parts", ())
            }

    def send(self, name: str, upload: str, number: int, content: bytes) -> str:
        """The destination refuses a part that was damaged on the way."""
        digest = hashlib.md5(content, usedforsecurity=False).digest()
        with _asking():
            answer = self._s3.upload_part(
                **self._at(name),
                UploadId=upload,
                PartNumber=number,
                Body=content,
                ContentMD5=base64.b64encode(digest).decode(),
            )
        return str(answer["ETag"])

    def finish(self, name: str, upload: str, etags: list[str]) -> None:
        parts = [{"PartNumber": number, "ETag": etag} for number, etag in enumerate(etags, 1)]
        with _asking():
            self._s3.complete_multipart_upload(
                **self._at(name), UploadId=upload, MultipartUpload={"Parts": parts}
            )

    def abandon(self, name: str, upload: str) -> None:
        with _asking():
            self._s3.abort_multipart_upload(**self._at(name), UploadId=upload)

    def _abandon_forgotten(self, name: str) -> None:
        """Their parts would take up room for good. A credential may not allow this, or the service
        may not offer it, and neither is a reason to have no copy."""
        key = self._at(name)["Key"]
        try:
            with _asking():
                answer = self._s3.list_multipart_uploads(Bucket=self._bucket, Prefix=key)
            for upload in answer.get("Uploads", ()):
                if upload["Key"] == key:
                    self.abandon(name, upload["UploadId"])
        except RemoteError:
            pass

    def _at(self, name: str) -> dict[str, str]:
        return {"Bucket": self._bucket, "Key": self._folder + name}
