"""The OpenID Connect boundary. Authlib does discovery, PKCE, state, nonce and token validation."""

import logging
import time
from dataclasses import dataclass, field
from typing import Any

import requests
from authlib.integrations.base_client import MismatchingStateError
from authlib.integrations.django_client import OAuth, OAuthError
from django.conf import settings
from django.http import HttpRequest
from joserfc import jwt
from joserfc.errors import JoseError
from joserfc.jwk import KeySet

logger = logging.getLogger(__name__)

LOGOUT_EVENT = "http://schemas.openid.net/event/backchannel-logout"
CLOCK_SKEW_SECONDS = 120


class ProviderError(Exception):
    """A sign-in failure with a stable code that is safe to show in a URL."""

    def __init__(self, code: str, detail: str = ""):
        super().__init__(detail or code)
        self.code = code


@dataclass(frozen=True)
class Claims:
    issuer: str
    subject: str
    auth_time: int
    id_token: str
    session_id: str = ""
    display_name: str = ""
    email: str = ""
    groups: frozenset[str] = field(default_factory=frozenset)


def _discovery_url() -> str:
    return f"{settings.OIDC_ISSUER}/.well-known/openid-configuration"


def _build_client() -> Any:
    registry = OAuth()
    registry.register(
        "provider",
        client_id=settings.OIDC_CLIENT_ID,
        client_secret=settings.OIDC_CLIENT_SECRET,
        server_metadata_url=_discovery_url(),
        issuer=settings.OIDC_ISSUER,  # Authlib rejects discovery documents from another issuer.
        client_kwargs={
            "scope": "openid profile email groups",
            "code_challenge_method": "S256",
            "default_timeout": settings.OIDC_TIMEOUT_SECONDS,
        },
    )
    return registry.create_client("provider")


_client: Any = None


def client() -> Any:
    """Build the client on first use, so the app starts and serves sessions during an outage."""
    global _client
    if _client is None:
        _client = _build_client()
    return _client


def reset_client() -> None:
    global _client
    _client = None


def _require_reachable() -> None:
    """Authlib caches discovery, so only a real request shows whether the provider answers now."""
    try:
        requests.get(_discovery_url(), timeout=settings.OIDC_PROBE_SECONDS).raise_for_status()
    except requests.RequestException as error:
        raise ProviderError("provider_unavailable", type(error).__name__) from error


def start(request: HttpRequest, flow: dict[str, Any], *, reauthenticate: bool) -> str:
    """Return the authorization URL and keep state, nonce, PKCE verifier and flow in the session."""
    redirect_uri = f"{settings.PUBLIC_ORIGIN}/auth/callback"
    extra = {"prompt": "login", "max_age": 0} if reauthenticate else {}
    _require_reachable()
    try:
        result = client().create_authorization_url(redirect_uri, **extra)
    except requests.RequestException as error:
        raise ProviderError("provider_unavailable", type(error).__name__) from error
    except (OAuthError, ValueError, RuntimeError) as error:
        raise ProviderError("provider_misconfigured", str(error)) from error
    client().save_authorize_data(request, redirect_uri=redirect_uri, odx=flow, **result)
    return result["url"]


def pending_flow(request: HttpRequest) -> dict[str, Any]:
    """Return the flow this browser started, or fail when the state is unknown, used or expired."""
    state = request.GET.get("state", "")
    data = client().framework.get_state_data(request.session, state)
    if not data or data.get("flow") != "authorize":
        raise ProviderError("invalid_state")
    return data["odx"]


def discard_flow(request: HttpRequest) -> None:
    client().framework.clear_state_data(request.session, request.GET.get("state", ""))


def finish(request: HttpRequest) -> Claims:
    """Exchange the code and validate the ID token. Call pending_flow first."""
    try:
        # RFC 9207: refuse a response that names, or should name, another issuer.
        metadata = client().load_server_metadata()
        response_issuer = request.GET.get("iss")
        required = metadata.get("authorization_response_iss_parameter_supported")
        if response_issuer != settings.OIDC_ISSUER and (response_issuer or required):
            raise ProviderError("invalid_response", "authorization response issuer mismatch")
        if error := request.GET.get("error"):
            raise ProviderError(
                "access_denied" if error == "access_denied" else "provider_error",
                error[:80],
            )
        token = client().authorize_access_token(request, leeway=CLOCK_SKEW_SECONDS)
    except requests.RequestException as error:
        raise ProviderError("provider_unavailable", type(error).__name__) from error
    except MismatchingStateError as error:
        raise ProviderError("invalid_state") from error
    except (OAuthError, JoseError, ValueError, RuntimeError) as error:
        raise ProviderError("invalid_response", type(error).__name__) from error
    finally:
        discard_flow(request)

    claims = token.get("userinfo")
    if not claims:
        raise ProviderError("invalid_response", "no ID token")
    return Claims(
        issuer=claims["iss"],
        subject=claims["sub"],
        auth_time=int(claims.get("auth_time") or 0),
        id_token=token["id_token"],
        session_id=claims.get("sid") or "",
        display_name=claims.get("name") or claims.get("preferred_username") or "",
        email=claims.get("email") or "",
        groups=frozenset(claims.get("groups") or []),
    )


def end_session_url(id_token: str) -> str | None:
    """Return the provider logout URL, or None when the provider does not answer right now."""
    try:
        _require_reachable()
        return client().create_logout_url(
            post_logout_redirect_uri=f"{settings.PUBLIC_ORIGIN}/signed-out",
            id_token_hint=id_token,
            client_id=settings.OIDC_CLIENT_ID,
        )["url"]
    except (ProviderError, requests.RequestException, OAuthError, ValueError, RuntimeError):
        return None


def verify_logout_token(token: str) -> dict[str, Any]:
    """Validate a logout token as described in OIDC Back-Channel Logout 1.0, section 2.6."""

    def decode(*, refresh: bool) -> jwt.Token:
        keys = KeySet.import_key_set(client().fetch_jwk_set(force=refresh))
        supported = client().server_metadata.get("id_token_signing_alg_values_supported", [])
        algorithms = [alg for alg in supported if alg != "none" and not alg.startswith("HS")]
        return jwt.decode(token, keys, algorithms=algorithms or ["RS256"])

    try:
        client().load_server_metadata()
        try:
            decoded = decode(refresh=False)
        except (JoseError, ValueError):
            decoded = decode(refresh=True)  # The provider may have rotated its keys.
        claims = decoded.claims
        jwt.JWTClaimsRegistry(
            leeway=CLOCK_SKEW_SECONDS,
            iss={"essential": True, "value": settings.OIDC_ISSUER},
            aud={"essential": True, "value": settings.OIDC_CLIENT_ID},
            iat={"essential": True},
            exp={"essential": True},
            jti={"essential": True},
        ).validate(claims)
    except requests.RequestException as error:
        raise ProviderError("provider_unavailable", type(error).__name__) from error
    except (OAuthError, JoseError, ValueError, RuntimeError) as error:
        raise ProviderError("invalid_logout_token", type(error).__name__) from error

    events = claims.get("events")
    typ = str(decoded.header.get("typ", "")).lower()
    if (
        typ not in {"logout+jwt", "application/logout+jwt"}
        or not isinstance(events, dict)
        or not isinstance(events.get(LOGOUT_EVENT), dict)
        or "nonce" in claims
        or not (claims.get("sub") or claims.get("sid"))
        or claims["iat"] > time.time() + CLOCK_SKEW_SECONDS
    ):
        raise ProviderError("invalid_logout_token")
    return dict(claims)
