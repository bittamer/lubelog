import json
import logging
import time
from collections.abc import Callable
from functools import wraps
from typing import Any
from urllib.parse import urlencode, urlsplit

from django.conf import settings
from django.contrib.auth import logout
from django.http import HttpRequest, HttpResponse, HttpResponseRedirect, JsonResponse
from django.middleware.csrf import get_token
from django.views.decorators.csrf import csrf_exempt
from django.views.decorators.http import require_GET, require_http_methods, require_POST

from . import provider, services, sessions
from .models import Garage, Identity

logger = logging.getLogger(__name__)
View = Callable[..., HttpResponse]


def error(code: str, status: int) -> JsonResponse:
    return JsonResponse({"code": code}, status=status)


def csrf_failure(request: HttpRequest, reason: str = "") -> JsonResponse:
    return error("csrf_failed", 403)


def account_changed(request: HttpRequest) -> bool:
    expected = request.headers.get("X-Expected-Account")
    return expected is not None and expected != request.user.get_username()


def signed_in(view: View) -> View:
    @wraps(view)
    def wrapper(request: HttpRequest, *args: Any, **kwargs: Any) -> HttpResponse:
        if not request.user.is_authenticated:
            return error("not_authenticated", 401)
        if account_changed(request):
            return error("different_account", 401)
        return view(request, *args, **kwargs)

    return wrapper


def recent_authentication(view: View) -> View:
    @wraps(view)
    def wrapper(request: HttpRequest, *args: Any, **kwargs: Any) -> HttpResponse:
        if not sessions.recently_authenticated(request):
            return error("reauthentication_required", 403)
        return view(request, *args, **kwargs)

    return wrapper


def body(request: HttpRequest) -> dict[str, Any]:
    try:
        data = json.loads(request.body or b"{}")
    except ValueError:
        return {}
    return data if isinstance(data, dict) else {}


def safe_path(value: Any) -> str:
    """Keep a same-origin path and query. Anything else becomes the home page."""
    if not isinstance(value, str) or len(value) > 512 or not value.isprintable():
        return "/"
    if not value.startswith("/") or value.startswith("//") or "\\" in value:
        return "/"
    parts = urlsplit(value)
    if parts.scheme or parts.netloc or parts.path.startswith(("/auth/", "/api/", "//")):
        return "/"
    return parts._replace(fragment="").geturl()


@require_GET
def session(request: HttpRequest) -> JsonResponse:
    data: dict[str, Any] = {"csrf_token": get_token(request), "account": None}
    if request.user.is_authenticated:
        policy = request.session[sessions.POLICY]
        identity = Identity.objects.filter(
            user=request.user, issuer=policy["issuer"], subject=policy["subject"]
        ).first()
        data["account"] = {
            "id": request.user.username,
            "display_name": identity.display_name if identity else "Recovery administrator",
            "email": identity.email if identity else "",
        }
        data["session"] = {
            "kind": policy["kind"],
            "auth_time": policy["auth_time"],
            "expires_at": sessions.expires_at(policy),
            "recently_authenticated": sessions.recently_authenticated(request),
        }
    return JsonResponse(data)


@require_POST
def login_start(request: HttpRequest) -> JsonResponse:
    """Return the authorization URL, so an outage shows inside the app instead of a dead page."""
    data = body(request)
    reauthenticate = data.get("reauthenticate") is True and request.user.is_authenticated
    flow = {
        "next": safe_path(data.get("next")),
        "kind": "shared" if data.get("shared_device") is True else "personal",
        "reauthenticate": request.user.username if reauthenticate else "",
        "started_at": int(time.time()),
    }
    try:
        url = provider.start(request, flow, reauthenticate=reauthenticate)
    except provider.ProviderError as failure:
        logger.warning("sign-in could not start: %s (%s)", failure.code, failure)
        return error(failure.code, 503)
    return JsonResponse({"authorization_url": url})


@require_GET
def callback(request: HttpRequest) -> HttpResponseRedirect:
    next_path = "/"
    try:
        flow = provider.pending_flow(request)
        next_path = flow["next"]
        claims = provider.finish(request)
        services.check_allowed(claims)
        user = services.resolve_user(claims)
        kind = flow["kind"]
        if flow["reauthenticate"]:
            if user.username != flow["reauthenticate"]:
                raise provider.ProviderError("different_account")
            if claims.auth_time < flow["started_at"] - provider.CLOCK_SKEW_SECONDS:
                raise provider.ProviderError("reauthentication_failed")
            kind = request.session.get(sessions.POLICY, {}).get("kind", kind)
        sessions.establish(request, user, kind, claims)
    except provider.ProviderError as failure:
        # An existing session survives a failed attempt.
        logger.warning("sign-in failed: %s (%s)", failure.code, failure)
        separator = "&" if "?" in next_path else "?"
        return HttpResponseRedirect(
            f"{next_path}{separator}{urlencode({'auth_error': failure.code})}"
        )
    return HttpResponseRedirect(next_path)


@require_POST
def logout_view(request: HttpRequest) -> JsonResponse:
    """End the local session first. Provider logout is optional and must not block it."""
    if account_changed(request):
        return error("different_account", 401)
    id_token = request.session.get(sessions.POLICY, {}).get("id_token", "")
    logout(request)
    result: dict[str, Any] = {"redirect": None}
    if body(request).get("provider") is True and id_token:
        result["redirect"] = provider.end_session_url(id_token)
        result["provider_unavailable"] = result["redirect"] is None
    return JsonResponse(result)


@csrf_exempt  # Server-to-server. The signed logout token authenticates the request.
@require_POST
def backchannel_logout(request: HttpRequest) -> HttpResponse:
    try:
        claims = provider.verify_logout_token(request.POST.get("logout_token", ""))
    except provider.ProviderError as failure:
        logger.warning("back-channel logout refused: %s (%s)", failure.code, failure)
        return error(failure.code, 503 if failure.code == "provider_unavailable" else 400)
    count = sessions.revoke_from_provider(claims)
    logger.info("back-channel logout ended %d session(s)", count)
    return HttpResponse()


@require_POST
def recover(request: HttpRequest) -> JsonResponse:
    token = body(request).get("token")
    user = services.redeem_recovery_token(token) if isinstance(token, str) else None
    if user is None:
        return error("invalid_recovery_link", 400)
    logout(request)
    sessions.establish(request, user, "recovery")
    logger.warning("recovery session started for %s", user.username)
    return JsonResponse({})


@require_POST
@signed_in
@recent_authentication
def revoke_other_sessions(request: HttpRequest) -> JsonResponse:
    count = sessions.revoke_user(request.user, keep=request.session.session_key)
    return JsonResponse({"revoked": count})


@require_http_methods(["GET", "PATCH"])
@signed_in
def garage(request: HttpRequest) -> JsonResponse:
    found = Garage.objects.filter(owner=request.user).first()
    if found is None:
        return error("no_garage", 404)
    if request.method == "PATCH":
        name = body(request).get("name")
        if not isinstance(name, str) or not 1 <= len(name.strip()) <= 80:
            return error("invalid_name", 400)
        found.name = name.strip()
        found.save()
    return JsonResponse({"name": found.name})


@require_GET
def flutter_index(request: HttpRequest, *args: Any) -> HttpResponse:
    index = settings.WEB_ROOT / "index.html"
    if not index.is_file():
        return HttpResponse(
            "Build the Flutter client first.", status=503, content_type="text/plain"
        )
    response = HttpResponse(index.read_bytes())
    response["Cache-Control"] = "no-cache"
    return response
