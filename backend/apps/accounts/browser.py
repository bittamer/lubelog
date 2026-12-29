"""Sign-in pages that the browser or the provider opens directly, outside the JSON API."""

import logging
from urllib.parse import parse_qsl, urlencode, urlsplit

from django.conf import settings
from django.contrib.auth import SESSION_KEY
from django.http import Http404, HttpRequest, HttpResponse, HttpResponseRedirect, JsonResponse
from django.utils.http import url_has_allowed_host_and_scheme
from django.views.decorators.csrf import csrf_exempt
from django.views.decorators.http import require_GET, require_POST

from . import modes, oidc, services, sessions

logger = logging.getLogger(__name__)

FLOW_SECONDS = 60 * 60  # As long as Authlib accepts an unfinished sign-in.
_LOGOUT_HINT = "odx.provider_logout"
_LOGOUT_SECONDS = 5 * 60
_NOT_A_PAGE = ("/api/", "/auth/", "/signed-out", "/sign-in")


@require_GET
def callback(request: HttpRequest) -> HttpResponse:
    """Receive the browser back from the provider. A failure leaves any existing session alone."""
    visit = None
    try:
        if not modes.allows_oidc():
            raise oidc.Refused(oidc.Reason.INVALID_STATE, "the installation switched to local mode")
        visit = oidc.resume(request)
        if visit.confirms:
            services.confirm_with_provider(request, visit)
            return _back_to(visit.return_to, "confirmed")
        services.sign_in_with_provider(request, visit)
        return HttpResponseRedirect(visit.return_to)
    except oidc.Refused as refusal:
        logger.warning("oidc.refused reason=%s detail=%s", refusal.reason, refusal)
        # Somebody who only confirms who they are is still signed in.
        if visit and visit.confirms and SESSION_KEY in request.session:
            return _back_to(visit.return_to, refusal.reason)
        return _to_sign_in(refusal.reason)


@require_GET
def provider_logout(request: HttpRequest) -> HttpResponse:
    """Second step of signing out of both. The app never sees the ID token this address carries."""
    id_token = request.session.pop(_LOGOUT_HINT, None)
    if not id_token:
        return _to_sign_in("signed_out")
    try:
        return HttpResponseRedirect(oidc.end_session_url(id_token))
    except oidc.Refused as refusal:
        logger.warning("oidc.logout_unavailable detail=%s", refusal)
        return _to_sign_in("provider_still_signed_in")


@require_GET
def signed_out(request: HttpRequest) -> HttpResponse:
    """Where the provider returns the browser after its own sign-out."""
    return _to_sign_in("signed_out")


@csrf_exempt  # Server to server. The provider's signature authenticates the request.
@require_POST
def backchannel_logout(request: HttpRequest) -> HttpResponse:
    if not modes.allows_oidc():
        raise Http404
    try:
        ended = oidc.verify_logout_token(request.POST.get("logout_token", ""))
    except oidc.Refused as refusal:
        logger.warning("oidc.logout_refused reason=%s detail=%s", refusal.reason, refusal)
        outage = refusal.reason is oidc.Reason.PROVIDER_UNAVAILABLE
        return JsonResponse({"error": "invalid_request"}, status=503 if outage else 400)
    count = sessions.end_provider_sessions(ended)
    logger.info("oidc.logout sessions=%d", count)
    return HttpResponse()


def prepare_provider_logout(request: HttpRequest, id_token: str) -> str:
    """Keep the hint for one more request. Return the address that uses it."""
    request.session[_LOGOUT_HINT] = id_token
    expire_anonymous(request, _LOGOUT_SECONDS)
    return f"{settings.PUBLIC_ORIGIN}/auth/provider-logout"


def expire_anonymous(request: HttpRequest, seconds: int) -> None:
    """Do not keep a visitor's unfinished business for the 30 days a session may last."""
    if SESSION_KEY not in request.session:
        request.session.set_expiry(seconds)


def safe_path(value: str) -> str:
    """Keep a path and query inside the app or its administration. Anything else becomes Home."""
    if (
        len(value) > 512
        or not value.isprintable()
        or not value.startswith("/")
        or value.startswith(_NOT_A_PAGE)
        or not url_has_allowed_host_and_scheme(value, allowed_hosts=None)
    ):
        return "/"
    return urlsplit(value)._replace(fragment="").geturl()


def _back_to(path: str, identity: str) -> HttpResponse:
    """Return to the page that needed proof and say what came of it."""
    parts = urlsplit(path)
    query = [pair for pair in parse_qsl(parts.query) if pair[0] != "identity"]
    query.append(("identity", identity))
    return HttpResponseRedirect(parts._replace(query=urlencode(query)).geturl())


def _to_sign_in(notice: str) -> HttpResponse:
    return HttpResponseRedirect(f"/sign-in?{urlencode({'notice': notice})}")
