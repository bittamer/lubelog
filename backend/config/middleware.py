from collections.abc import Callable

from django.conf import settings
from django.http import HttpRequest, HttpResponse


class ResponseHeadersMiddleware:
    """Add the headers Django has no setting for, on API responses and static files alike."""

    def __init__(self, get_response: Callable[[HttpRequest], HttpResponse]) -> None:
        self.get_response = get_response

    def __call__(self, request: HttpRequest) -> HttpResponse:
        response = self.get_response(request)
        response["Content-Security-Policy"] = settings.CONTENT_SECURITY_POLICY
        # With the opener policy, this lets Chromium run Flutter's threaded renderer and,
        # later, SQLite in the origin private file system.
        response["Cross-Origin-Embedder-Policy"] = "require-corp"
        response["Cross-Origin-Resource-Policy"] = "same-origin"
        if request.path.startswith(("/api/", "/auth/", "/admin/", "/print/")):
            # Only a view that names its own policy, such as a photo, may be kept anywhere.
            response.headers.setdefault("Cache-Control", "no-store")
        return response
