"""Server-side session policy. The browser only ever holds an opaque session cookie."""

import time
from collections.abc import Callable
from typing import Any

from django.conf import settings
from django.contrib.auth import SESSION_KEY, login
from django.contrib.auth.models import User
from django.contrib.sessions.models import Session
from django.http import HttpRequest

from .provider import Claims

POLICY = "odx"


def limits(kind: str) -> tuple[int, int]:
    """Return the idle and absolute limits in seconds."""
    if kind == "recovery":
        return settings.RECOVERY_SESSION_SECONDS, settings.RECOVERY_SESSION_SECONDS
    if kind == "shared":
        return settings.SHARED_IDLE_SECONDS, settings.SHARED_ABSOLUTE_SECONDS
    return settings.SESSION_IDLE_SECONDS, settings.SESSION_ABSOLUTE_SECONDS


def establish(request: HttpRequest, user: User, kind: str, claims: Claims | None = None) -> None:
    """Sign the user in. Django rotates the session key and the CSRF token."""
    login(request, user, backend="django.contrib.auth.backends.ModelBackend")
    now = int(time.time())
    request.session[POLICY] = {
        "kind": kind,
        "established_at": now,
        "seen_at": now,
        "auth_time": claims.auth_time if claims else now,
        "issuer": claims.issuer if claims else "",
        "subject": claims.subject if claims else "",
        "sid": claims.session_id if claims else "",
        "id_token": claims.id_token if claims else "",
    }
    _set_cookie_lifetime(request, kind)


def _set_cookie_lifetime(request: HttpRequest, kind: str) -> None:
    # 0 makes a browser-session cookie. enforce() still applies the server-side limits to it.
    request.session.set_expiry(limits(kind)[0] if kind == "personal" else 0)


def expires_at(policy: dict[str, Any]) -> int:
    idle, absolute = limits(policy["kind"])
    return min(policy["seen_at"] + idle, policy["established_at"] + absolute)


def enforce(request: HttpRequest) -> None:
    """End a session past its limits and slide an active one."""
    policy = request.session.get(POLICY)
    now = int(time.time())
    if not policy or expires_at(policy) <= now:
        request.session.flush()
        return
    # Write at most about 100 times per idle window rather than on every request.
    if now - policy["seen_at"] >= max(1, limits(policy["kind"])[0] // 100):
        policy["seen_at"] = now
        request.session[POLICY] = policy
        _set_cookie_lifetime(request, policy["kind"])


def recently_authenticated(request: HttpRequest) -> bool:
    policy = request.session.get(POLICY, {})
    return time.time() - policy.get("auth_time", 0) <= settings.RECENT_AUTH_SECONDS


def revoke(matches: Callable[[dict[str, Any]], bool], *, keep: str | None = None) -> int:
    """Delete matching sessions. Scanning suits one garage installation, not a large service."""
    count = 0
    for row in Session.objects.exclude(session_key=keep).iterator():
        data = row.get_decoded()
        if SESSION_KEY in data and matches(data):
            row.delete()
            count += 1
    return count


def revoke_user(user: User, *, keep: str | None = None) -> int:
    return revoke(lambda data: data[SESSION_KEY] == str(user.pk), keep=keep)


def revoke_from_provider(claims: dict[str, Any]) -> int:
    """Apply a verified logout token: one provider session, or every session of the subject."""

    def matches(data: dict[str, Any]) -> bool:
        policy = data.get(POLICY, {})
        if policy.get("issuer") != claims["iss"]:
            return False
        if claims.get("sub") and policy.get("subject") != claims["sub"]:
            return False
        if claims.get("sid"):
            return policy.get("sid") == claims["sid"]
        # A delayed delivery must not end a session established after the logout happened.
        return policy.get("established_at", 0) <= claims["iat"]

    return revoke(matches)
