"""Decide what an uploaded file is by its contents, and what of it to store."""

import hashlib
import io
import math
import unicodedata
from dataclasses import dataclass
from typing import Any

from django.core.files.base import ContentFile, File
from django.core.files.uploadedfile import UploadedFile
from rest_framework import status
from rest_framework.exceptions import APIException

from apps.operations import installation
from apps.vehicles.photos import InvalidPhoto, PhotoTooLarge, plain_picture

from .models import AttachmentKind

MAX_NAME = 120
# A receipt is long and narrow, so a limit on its longest edge would shrink the print until nobody
# can read it. This limits the area instead: an A4 page keeps about 285 dots per inch.
MAX_STORED_PIXELS = 8_000_000
_PDF_START = b"%PDF-"


class FileTooLarge(APIException):
    status_code = status.HTTP_413_REQUEST_ENTITY_TOO_LARGE
    default_code = "file_too_large"
    default_detail = "That file is over the size limit, or a photo over 64 megapixels."


class UnsupportedFile(APIException):
    status_code = status.HTTP_400_BAD_REQUEST
    default_code = "unsupported_file"
    default_detail = "Use a PDF, or a JPEG, PNG or WebP photo."


@dataclass(frozen=True)
class Prepared:
    kind: AttachmentKind
    name: str
    content: "File[Any]"
    size: int


def digest(upload: "UploadedFile[Any]") -> str:
    upload.seek(0)
    found = hashlib.file_digest(upload, "sha256").hexdigest()
    upload.seek(0)
    return found


def looks_like_pdf(start: bytes) -> bool:
    """Judge by the first 64 bytes.

    Some programs write a byte order mark or a blank line first. Anything else in front could make
    the same bytes mean something different elsewhere.
    """
    return start.removeprefix(b"\xef\xbb\xbf").lstrip().startswith(_PDF_START)


def prepare(upload: "UploadedFile[Any]") -> Prepared:
    """A PDF stays exactly as it is. A photo is encoded again without its location."""
    size = upload.size or 0
    if size > installation.max_upload_bytes():
        raise FileTooLarge
    upload.seek(0)
    is_pdf = looks_like_pdf(upload.read(64))
    upload.seek(0)
    if is_pdf:
        return Prepared(AttachmentKind.PDF, _name(upload.name, AttachmentKind.PDF), upload, size)
    try:
        picture = plain_picture(upload, _readable)
    except PhotoTooLarge as error:
        raise FileTooLarge from error
    except InvalidPhoto as error:
        raise UnsupportedFile from error
    out = io.BytesIO()
    # Full color resolution keeps red stamps and blue ink as sharp as black print.
    picture.save(out, "JPEG", quality=88, subsampling=0, optimize=True, progressive=True)
    content = out.getvalue()
    return Prepared(
        AttachmentKind.IMAGE,
        _name(upload.name, AttachmentKind.IMAGE),
        ContentFile(content),
        len(content),
    )


def _readable(width: int, height: int) -> tuple[int, int]:
    scale = min(1.0, math.sqrt(MAX_STORED_PIXELS / (width * height)))
    return max(1, int(width * scale)), max(1, int(height * scale))


def _name(given: str | None, kind: AttachmentKind) -> str:
    """What to call the file, with the ending of what is really stored."""
    text = "".join(c for c in given or "" if unicodedata.category(c)[0] != "C")
    text = " ".join(text.replace("\\", "/").rsplit("/", 1)[-1].split())
    stem = text.rsplit(".", 1)[0].strip(". ") or "file"
    ending = f".{kind.extension}"
    return stem[: MAX_NAME - len(ending)] + ending
