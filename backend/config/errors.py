"""One error shape for the whole API: a stable code, a readable detail and any field messages."""

from typing import Any

from django.http import HttpRequest, HttpResponse, HttpResponseNotFound, JsonResponse
from rest_framework import serializers
from rest_framework.exceptions import APIException, ErrorDetail, ValidationError
from rest_framework.response import Response
from rest_framework.views import exception_handler as drf_exception_handler


class ApiErrorSerializer(serializers.Serializer[Any]):
    code = serializers.CharField(help_text="Stable identifier for clients to act on.")
    detail = serializers.CharField(help_text="Explanation in English.")
    field_errors = serializers.DictField(
        child=serializers.ListField(child=serializers.CharField()),
        help_text="Messages by field name. Empty unless validation failed.",
    )


def _body(code: str, detail: str, field_errors: Any = None) -> dict[str, Any]:
    return {"code": code, "detail": detail, "field_errors": field_errors or {}}


def exception_handler(exc: Exception, context: dict[str, Any]) -> Response | None:
    response = drf_exception_handler(exc, context)
    if response is None:
        return None
    if isinstance(exc, ValidationError):
        fields = exc.detail if isinstance(exc.detail, dict) else {"non_field_errors": exc.detail}
        response.data = _body("invalid", "Some fields need attention.", fields)
    elif isinstance(exc, APIException) and isinstance(exc.detail, ErrorDetail):
        response.data = _body(exc.detail.code or exc.default_code, str(exc.detail))
    else:  # Django's own Http404 and PermissionDenied
        code = "not_found" if response.status_code == 404 else "permission_denied"
        response.data = _body(code, str(response.data["detail"]))
    return response


def not_found(request: HttpRequest, exception: Exception) -> HttpResponse:
    if request.path.startswith("/api/"):
        return JsonResponse(_body("not_found", "Not found."), status=404)
    return HttpResponseNotFound("Not found.", content_type="text/plain")


def server_error(request: HttpRequest) -> HttpResponse:
    return JsonResponse(_body("server_error", "Something went wrong on the server."), status=500)
