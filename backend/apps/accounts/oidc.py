"""The OpenID Connect boundary: one provider per installation, found through discovery.

Authlib does PKCE, state, nonce and ID token validation. Each flow builds its own client, so every
sign-in starts with a fresh discovery request. That request also shows whether the provider answers
before anyone is sent there, and no replaced signing key stays in memory.
"""

from collections.abc import Iterator
from contextlib import contextmanager
from dataclasses import dataclass, field
from enum import StrEnum
from typing import Any

from authlib.common.errors import OAuthError
from authlib.integrations.django_client import DjangoIntegration, DjangoOAuth2App
from django.conf import settings
from django.http import HttpRequest
from joserfc import jwt
from joserfc.errors import JoseError
from joserfc.jwk import KeySet
from requests import RequestException

CLOCK_SKEW_SECONDS = 120
TIMEOUT_SECONDS = 4  # For each request, so a stuck provider cannot hold a web thread for long.
_LOGOUT_EVENT = "http://schemas.openid.net/event/backchannel-logout"
_MALFORMED = (OAuthError, JoseError, ValueError, TypeError, LookupError, RuntimeError)


class Reason(StrEnum):
    """Why a sign-in stopped. The value reaches the client in an address, so it says no more."""

    ACCESS_DENIED = "access_denied"
    NOT_ALLOWED = "not_allowed"
    ACCOUNT_DISABLED = "account_disabled"
    PROVIDER_UNAVAILABLE = "provider_unavailable"
    INVALID_STATE = "invalid_state"
    INVALID_RESPONSE = "invalid_response"


class Refused(Exception):
    def __init__(self, reason: Reason, detail: str = "") -> None:
        super().__init__(detail)
        self.reason = reason


@dataclass(frozen=True)
class Claims:
    """What the provider vouches for. Issuer and subject identify a person, the rest is display."""

    issuer: str
    subject: str
    id_token: str = field(repr=False)
    session_id: str = ""
    username: str = ""
    display_name: str = ""
    email: str = ""
    groups: frozenset[str] = frozenset()


@dataclass(frozen=True)
class EndedSession:
    """A verified back-channel logout. An empty session_id means every session of the subject."""

    issuer: str
    subject: str
    session_id: str
    issued_at: int


def start(request: HttpRequest, return_to: str) -> str:
    """Return the authorization URL. State, nonce, verifier and return path stay in the session."""
    app = _client()
    redirect_uri = f"{settings.PUBLIC_ORIGIN}/auth/callback"
    with _refusing(malformed=Reason.PROVIDER_UNAVAILABLE):
        flow = app.create_authorization_url(redirect_uri)
    app.save_authorize_data(request, redirect_uri=redirect_uri, return_to=return_to, **flow)
    return str(flow["url"])


def finish(request: HttpRequest) -> tuple[Claims, str]:
    """Validate the provider's answer. Return who signed in and where they were going."""
    app = _client()
    session, state = request.session, request.GET.get("state", "")
    flow = app.framework.get_state_data(session, state)
    if not flow or flow.get("flow") != "authorize":
        raise Refused(Reason.INVALID_STATE)
    try:
        with _refusing():
            metadata = app.load_server_metadata()
            _check_response(request, metadata)
            token = app.authorize_access_token(request, leeway=CLOCK_SKEW_SECONDS)
            return _claims(app, token, metadata), flow["return_to"]
    finally:
        app.framework.clear_state_data(session, state)  # One attempt, whatever came of it.


def end_session_url(id_token: str) -> str:
    """Where the browser ends the provider's own session."""
    with _refusing(malformed=Reason.PROVIDER_UNAVAILABLE):
        result = _client().create_logout_url(
            post_logout_redirect_uri=f"{settings.PUBLIC_ORIGIN}/signed-out",
            id_token_hint=id_token,
            client_id=settings.OIDC_CLIENT_ID,
        )
    return str(result["url"])


def verify_logout_token(token: str) -> EndedSession:
    """Validate a logout token as in OpenID Connect Back-Channel Logout 1.0, section 2.6.

    A replayed token needs no memory of its jti. It can only end the same sessions again.
    """
    if token.count(".") != 2:
        raise Refused(Reason.INVALID_RESPONSE, "not a signed token")
    app = _client()
    with _refusing():
        metadata = app.load_server_metadata()
        supported = metadata.get("id_token_signing_alg_values_supported") or ["RS256"]
        algorithms = [name for name in supported if name != "none" and not name.startswith("HS")]
        keys = KeySet.import_key_set(app.fetch_jwk_set())
        claims = jwt.decode(token, keys, algorithms=algorithms).claims
        jwt.JWTClaimsRegistry(
            leeway=CLOCK_SKEW_SECONDS,
            iss={"essential": True, "value": metadata["issuer"]},
            aud={"essential": True, "value": settings.OIDC_CLIENT_ID},
            iat={"essential": True},
            exp={"essential": True},
            jti={"essential": True},
            sub={"essential": True},
        ).validate(claims)
        events = claims.get("events")
        if not isinstance(events, dict) or not isinstance(events.get(_LOGOUT_EVENT), dict):
            raise ValueError("no logout event")
        if "nonce" in claims:
            raise ValueError("an ID token is not a logout token")
        return EndedSession(
            issuer=settings.OIDC_ISSUER,
            subject=str(claims["sub"]),
            session_id=_text(claims, "sid"),
            issued_at=int(claims["iat"]),
        )


def _client() -> DjangoOAuth2App:
    # Groups are personal data, so ask for them only when they decide something.
    scope = "openid profile email" + (" groups" if settings.OIDC_ALLOWED_GROUP else "")
    return DjangoOAuth2App(
        DjangoIntegration("provider"),
        "provider",
        client_id=settings.OIDC_CLIENT_ID,
        client_secret=settings.OIDC_CLIENT_SECRET,
        # Authlib refuses a document whose issuer does not belong to this address.
        server_metadata_url=f"{settings.OIDC_ISSUER}/.well-known/openid-configuration",
        client_kwargs={
            "scope": scope,
            "code_challenge_method": "S256",
            "default_timeout": TIMEOUT_SECONDS,
        },
    )


@contextmanager
def _refusing(malformed: Reason = Reason.INVALID_RESPONSE) -> Iterator[None]:
    """Turn library errors into a Refused. Its detail names the error and never holds a token."""
    try:
        yield
    except RequestException as error:
        raise Refused(Reason.PROVIDER_UNAVAILABLE, type(error).__name__) from error
    except _MALFORMED as error:
        code = f" {error.error!r:.80}" if isinstance(error, (OAuthError, JoseError)) else ""
        raise Refused(malformed, f"{type(error).__name__}{code}") from error


def _check_response(request: HttpRequest, metadata: dict[str, Any]) -> None:
    """Refuse an error, or an answer from another issuer (RFC 9207)."""
    issuer = request.GET.get("iss")
    expected = metadata.get("authorization_response_iss_parameter_supported")
    if issuer != metadata["issuer"] and (issuer or expected):
        raise Refused(Reason.INVALID_RESPONSE, "the answer names another issuer")
    if error := request.GET.get("error"):
        reason = {
            "access_denied": Reason.ACCESS_DENIED,
            "server_error": Reason.PROVIDER_UNAVAILABLE,
            "temporarily_unavailable": Reason.PROVIDER_UNAVAILABLE,
        }.get(error, Reason.INVALID_RESPONSE)
        raise Refused(reason, f"{error!r:.80}")


def _claims(app: DjangoOAuth2App, token: Any, metadata: dict[str, Any]) -> Claims:
    verified = token.get("userinfo")
    if not verified:
        raise Refused(Reason.INVALID_RESPONSE, "no ID token")
    subject = verified["sub"]
    # The specification allows 255 ASCII characters.
    if not isinstance(subject, str) or not 0 < len(subject) <= 255 or not subject.isprintable():
        raise Refused(Reason.INVALID_RESPONSE, "unusable subject")
    wanted = {"name", "email"} | ({"groups"} if settings.OIDC_ALLOWED_GROUP else set())
    claims = dict(verified)
    if not wanted <= claims.keys() and metadata.get("userinfo_endpoint"):
        # Some providers keep these out of the ID token. Authlib checks that the subject matches.
        claims = {**app.userinfo(token=token), **claims}
    groups = claims.get("groups")
    return Claims(
        issuer=settings.OIDC_ISSUER,
        subject=subject,
        id_token=token["id_token"],
        session_id=_text(claims, "sid"),
        username=_text(claims, "preferred_username"),
        display_name=_text(claims, "name"),
        email=_text(claims, "email"),
        # Anything but a list counts as no groups, which a group rule refuses.
        groups=frozenset(name for name in groups if isinstance(name, str))
        if isinstance(groups, list)
        else frozenset(),
    )


def _text(claims: dict[str, Any], name: str) -> str:
    value = claims.get(name)
    return value.strip() if isinstance(value, str) and value.isprintable() else ""
