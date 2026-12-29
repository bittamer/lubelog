"""Server-side session limits. The browser only holds an opaque cookie."""

import time
from enum import StrEnum
from typing import Any

from django.conf import settings
from django.contrib.auth import SESSION_KEY, login
from django.contrib.sessions.backends.base import SessionBase
from django.http import HttpRequest

from . import modes
from .models import User

POLICY = "odx"


class Method(StrEnum):
    """How the person proved who they are. OIDC and recovery sign-ins add their own."""

    PASSWORD = "password"  # noqa: S105


def establish(request: HttpRequest, user: User, method: Method) -> None:
    """Sign the user in. Django issues a new session key and a new CSRF token."""
    login(request, user)
    now = int(time.time())
    _store(request.session, {"method": method.value, "established_at": now, "seen_at": now}, now)


def enforce(session: SessionBase) -> None:
    """End a signed-in session that is past its limits, and extend an active one."""
    if SESSION_KEY not in session:
        return
    policy = session.get(POLICY)
    now = int(time.time())
    if not policy or not _method_allowed(policy["method"]) or _expires_at(policy) <= now:
        session.flush()
        return
    # About 100 writes per idle period keep it sliding without one on every request.
    if now - policy["seen_at"] >= settings.SESSION_IDLE_SECONDS // 100:
        _store(session, {**policy, "seen_at": now}, now)


def _method_allowed(method: str) -> bool:
    # Switching the installation to OIDC-only also ends sessions that began with a password.
    return method != Method.PASSWORD or modes.allows_passwords()


def _expires_at(policy: dict[str, Any]) -> int:
    idle_end: int = policy["seen_at"] + settings.SESSION_IDLE_SECONDS
    absolute_end: int = policy["established_at"] + settings.SESSION_ABSOLUTE_SECONDS
    return min(idle_end, absolute_end)


def _store(session: SessionBase, policy: dict[str, Any], now: int) -> None:
    session[POLICY] = policy
    session.set_expiry(_expires_at(policy) - now)
