"""Serve the built Flutter app beside the API."""

import re
from typing import Any

from django.conf import settings
from django.http import Http404, HttpRequest, HttpResponse
from django.views.decorators.http import require_safe

# Flutter puts a content hash in these names. tools/build-web.sh puts the engine revision in the
# renderer's directory, and PDF.js has its version there. Everything else keeps its name between
# releases.
_IMMUTABLE = re.compile(
    r"/(?:.+\.[0-9a-f]{8,64}\.[a-z0-9.]+|canvaskit-[0-9a-f]{40}/.+|pdfjs-[0-9.]+/.+)"
)


def is_immutable(path: str, url: str) -> bool:
    return _IMMUTABLE.fullmatch(url) is not None


def add_static_headers(headers: Any, path: str, url: str) -> None:
    if not is_immutable(path, url):
        headers["Cache-Control"] = "no-cache"


@require_safe
def app(request: HttpRequest, path: str = "") -> HttpResponse:
    """Return the app shell for a client route. A missing file stays a 404."""
    index = settings.WEB_ROOT / "index.html"
    if "." in path.rsplit("/", 1)[-1] or not index.is_file():
        raise Http404
    return HttpResponse(index.read_bytes(), headers={"Cache-Control": "no-cache"})
