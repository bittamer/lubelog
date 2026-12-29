from collections.abc import Callable

from django.http import HttpRequest, HttpResponse

from . import sessions


class SessionPolicyMiddleware:
    """Apply session limits before anything reads request.user."""

    def __init__(self, get_response: Callable[[HttpRequest], HttpResponse]) -> None:
        self.get_response = get_response

    def __call__(self, request: HttpRequest) -> HttpResponse:
        sessions.enforce(request.session)
        return self.get_response(request)
