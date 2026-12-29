"""Server-side session limits. The browser only holds an opaque cookie."""

import time
from typing import Any

from django.conf import settings
from django.contrib.auth import SESSION_KEY, login
from django.contrib.sessions.backends.base import SessionBase
from django.contrib.sessions.models import Session
from django.db import models
from django.http import HttpRequest

from . import modes, oidc
from .models import User

POLICY = "odx"


class Method(models.TextChoices):
    """How the person proved who they are. Recovery sign-ins will add their own."""

    PASSWORD = "password"  # noqa: S105
    OIDC = "oidc"


def establish(
    request: HttpRequest, user: User, method: Method, claims: oidc.Claims | None = None
) -> None:
    """Sign the user in. Django issues a new session key and a new CSRF token."""
    login(request, user)
    now = int(time.time())
    policy = {"method": method.value, "established_at": now, "seen_at": now}
    if claims:
        # The ID token serves only to end the provider's session. It never leaves the server
        # except in that one redirect.
        policy |= {
            "issuer": claims.issuer,
            "subject": claims.subject,
            "sid": claims.session_id,
            "id_token": claims.id_token,
        }
    _store(request.session, policy, now)


def method_of(session: SessionBase) -> str | None:
    policy = session.get(POLICY)
    return policy["method"] if policy else None


def end_provider_sessions(ended: oidc.EndedSession) -> int:
    """Delete the sessions a verified logout names. Reading every row suits one household."""
    count = 0
    for row in Session.objects.iterator():
        policy = row.get_decoded().get(POLICY) or {}
        if (policy.get("issuer"), policy.get("subject")) != (ended.issuer, ended.subject):
            continue
        if ended.session_id and policy["sid"]:
            matches = policy["sid"] == ended.session_id
        else:
            # A late delivery must not end a session that began well after the logout.
            matches = policy["established_at"] <= ended.issued_at + oidc.CLOCK_SKEW_SECONDS
        if matches:
            row.delete()
            count += 1
    return count


def enforce(session: SessionBase) -> None:
    """End a signed-in session that is past its limits, and extend an active one."""
    if SESSION_KEY not in session:
        return
    policy = session.get(POLICY)
    now = int(time.time())
    if not policy or not _still_allowed(policy) or _expires_at(policy) <= now:
        session.flush()
        return
    # About 100 writes per idle period keep it sliding without one on every request.
    if now - policy["seen_at"] >= settings.SESSION_IDLE_SECONDS // 100:
        _store(session, {**policy, "seen_at": now}, now)


def _still_allowed(policy: dict[str, Any]) -> bool:
    """Changing the mode or the provider ends the sessions that began the old way."""
    if policy["method"] == Method.OIDC:
        # Another provider could never report the end of this one's sessions.
        return modes.allows_oidc() and policy["issuer"] == settings.OIDC_ISSUER
    return modes.allows_passwords()


def _expires_at(policy: dict[str, Any]) -> int:
    idle_end: int = policy["seen_at"] + settings.SESSION_IDLE_SECONDS
    absolute_end: int = policy["established_at"] + settings.SESSION_ABSOLUTE_SECONDS
    return min(idle_end, absolute_end)


def _store(session: SessionBase, policy: dict[str, Any], now: int) -> None:
    session[POLICY] = policy
    session.set_expiry(_expires_at(policy) - now)
