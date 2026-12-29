"""Server-side session limits and recent proof. The browser only holds an opaque cookie."""

from datetime import UTC, datetime, timedelta

from django.conf import settings
from django.contrib.auth import (
    HASH_SESSION_KEY,
    SESSION_KEY,
    login,
    logout,
    update_session_auth_hash,
)
from django.contrib.sessions.backends.base import SessionBase
from django.contrib.sessions.models import Session
from django.core.management import call_command
from django.db import transaction
from django.db.models import Q, QuerySet
from django.http import HttpRequest
from django.middleware.csrf import rotate_token
from django.utils import timezone

from apps.operations import installation

from . import devices, modes, oidc
from .authentication import ReauthenticationRequired
from .models import RecoveryToken, SessionMethod, User, UserSession

_ID_TOKEN = "odx.id_token"  # noqa: S105
_TOUCH_SECONDS = 5 * 60


def establish(
    request: HttpRequest,
    user: User,
    method: SessionMethod,
    *,
    shared_device: bool = False,
    claims: oidc.Claims | None = None,
) -> None:
    """Sign the user in with a new session key and a new CSRF token."""
    before = request.session.session_key
    with transaction.atomic():
        login(request, user)
        # Django keeps the key when the same person signs in again.
        request.session.cycle_key()
        UserSession.objects.filter(session_key=before).delete()
        request.session.pop(_ID_TOKEN, None)
        now = timezone.now()
        record = UserSession(
            session_key=request.session.session_key or "",
            user=user,
            method=method,
            is_shared_device=shared_device,
            device_label=devices.label(request.headers.get("User-Agent", "")),
            established_at=now,
            reauthenticated_at=_proved_at(claims, now) if claims else now,
            last_seen_at=now,
        )
        if claims:
            record.oidc_issuer = claims.issuer
            record.oidc_subject = claims.subject
            _keep_provider_session(request.session, record, claims)
        record.expires_at = expires_at(record)
        record.save()
        _set_expiry(request.session, record, now)


def enforce(session: SessionBase) -> None:
    """End a signed-in session that is past its limits, and extend an active one."""
    if SESSION_KEY not in session:
        return
    record = _record(session)
    now = timezone.now()
    if record is None or not _is_open(record, now):
        if record:
            _end(UserSession.objects.filter(pk=record.pk))
        session.flush()
        return
    # Often enough for "last seen" and a sliding end, without a write on every request.
    interval = min(_TOUCH_SECONDS, _limits(record)[0] // 100)
    if now - record.last_seen_at >= timedelta(seconds=interval):
        record.last_seen_at = now
        # An update, because save() would bring back a row that was just revoked.
        UserSession.objects.filter(pk=record.pk).update(
            last_seen_at=now, expires_at=expires_at(record)
        )
        _set_expiry(session, record, now)


def end_current(request: HttpRequest) -> str | None:
    """Sign this browser out. Return the provider's ID token if the session had one."""
    id_token: str | None = request.session.get(_ID_TOKEN)
    UserSession.objects.filter(session_key=request.session.session_key).delete()
    logout(request)
    return id_token


def current(request: HttpRequest) -> UserSession | None:
    return _record(request.session)


# Recent proof


def is_recent(record: UserSession) -> bool:
    if record.reauthenticated_at is None:
        return False
    return timezone.now() - record.reauthenticated_at <= timedelta(seconds=settings.REAUTH_SECONDS)


def has_recent_proof(request: HttpRequest) -> bool:
    record = current(request)
    return record is not None and is_recent(record)


def require_recent_authentication(request: HttpRequest) -> None:
    """Call this first in every sensitive action, before anything changes.

    It raises an APIException that clients answer by asking for proof and trying again.
    """
    if not has_recent_proof(request):
        raise ReauthenticationRequired


def record_proof(request: HttpRequest, claims: oidc.Claims | None = None) -> None:
    """The person just proved again who they are. The session goes on."""
    record = current(request)
    if record is None:
        raise ReauthenticationRequired
    record.reauthenticated_at = timezone.now()
    if claims and record.method == SessionMethod.OIDC:
        # The provider may have begun a new session of its own, and will report the end of that.
        record.oidc_subject = claims.subject
        _keep_provider_session(request.session, record, claims)
    UserSession.objects.filter(pk=record.pk).update(
        reauthenticated_at=record.reauthenticated_at,
        oidc_subject=record.oidc_subject,
        oidc_session_id=record.oidc_session_id,
    )


# Listing and revoking


def open_sessions(user: User) -> list[UserSession]:
    """The sessions that would still be accepted, the latest one first."""
    now = timezone.now()
    stored = Session.objects.values("session_key")
    records = user.sessions.select_related("user").filter(session_key__in=stored)
    return [record for record in records if _is_open(record, now)]


def revoke_all(user: User | None = None) -> int:
    """End every session of one account, or of everybody."""
    if user:
        return _end(user.sessions.all())
    with transaction.atomic():
        count = _end(UserSession.objects.all())
        Session.objects.all().delete()
    return count


def revoke_others(request: HttpRequest, user: User) -> int:
    return _end(user.sessions.exclude(session_key=request.session.session_key))


def revoke_one(record: UserSession) -> None:
    _end(UserSession.objects.filter(pk=record.pk))


def revoke_identity(issuer: str, subject: str) -> int:
    """End what a provider identity opened, after it stopped opening that account."""
    return _end(UserSession.objects.filter(oidc_issuer=issuer, oidc_subject=subject))


def end_provider_sessions(ended: oidc.EndedSession) -> int:
    """End the sessions a verified logout names."""
    # A late delivery must not end a session that began well after the logout.
    latest = datetime.fromtimestamp(ended.issued_at + oidc.CLOCK_SKEW_SECONDS, tz=UTC)
    named = Q(established_at__lte=latest)
    if ended.session_id:
        named = Q(oidc_session_id=ended.session_id) | (Q(oidc_session_id="") & named)
    return _end(
        UserSession.objects.filter(named, oidc_issuer=ended.issuer, oidc_subject=ended.subject)
    )


def password_changed(request: HttpRequest, user: User, *, revoke_others: bool) -> None:
    """Give this session a new key and CSRF token. Django distrusts the user's other sessions
    after a password change, so the ones that should stay need the new hash."""
    others = user.sessions.exclude(session_key=request.session.session_key)
    if revoke_others:
        _end(others)
    else:
        for row in Session.objects.filter(session_key__in=others.values("session_key")):
            data = {**row.get_decoded(), HASH_SESSION_KEY: user.get_session_auth_hash()}
            Session.objects.filter(pk=row.pk).update(session_data=Session.objects.encode(data))
    before = request.session.session_key
    update_session_auth_hash(request, user)
    UserSession.objects.filter(session_key=before).update(session_key=request.session.session_key)
    rotate_token(request)


def clear_expired() -> None:
    """Remove what has ended. Runs as a daily job and is safe to repeat."""
    now = timezone.now()
    call_command("clearsessions")
    _end(UserSession.objects.filter(expires_at__lte=now))
    UserSession.objects.exclude(session_key__in=Session.objects.values("session_key")).delete()
    RecoveryToken.objects.filter(expires_at__lte=now).delete()


def _record(session: SessionBase) -> UserSession | None:
    records = UserSession.objects.select_related("user")
    return records.filter(session_key=session.session_key).first() if session.session_key else None


def _end(records: "QuerySet[UserSession]") -> int:
    with transaction.atomic():
        keys = list(records.values_list("session_key", flat=True))
        Session.objects.filter(session_key__in=keys).delete()
        return UserSession.objects.filter(session_key__in=keys).delete()[0]


def _is_open(record: UserSession, now: datetime) -> bool:
    return _mode_allows(record) and record.user.can_sign_in and expires_at(record) > now


def _mode_allows(record: UserSession) -> bool:
    """Changing the mode or the provider ends the sessions that began the old way."""
    match record.method:
        case SessionMethod.PASSWORD:
            return modes.allows_passwords()
        case SessionMethod.OIDC:
            # Another provider could never report the end of this one's sessions.
            return modes.allows_oidc() and record.oidc_issuer == settings.OIDC_ISSUER
        case _:
            return True  # An operator vouched for a recovery session, in any mode.


def _limits(record: UserSession) -> tuple[int, int]:
    """Seconds without use, and in total. A way around the usual sign-in must not last either."""
    if record.is_shared_device or record.method == SessionMethod.RECOVERY:
        return settings.SHARED_SESSION_IDLE_SECONDS, settings.SHARED_SESSION_ABSOLUTE_SECONDS
    return settings.SESSION_IDLE_SECONDS, settings.SESSION_ABSOLUTE_SECONDS


def expires_at(record: UserSession) -> datetime:
    """Computed from today's settings, so a shorter limit reaches existing sessions."""
    idle, absolute = _limits(record)
    ends = [
        record.last_seen_at + timedelta(seconds=idle),
        record.established_at + timedelta(seconds=absolute),
    ]
    if record.user.expires_at:
        ends.append(record.user.expires_at)
    return min(ends)


def offline_seconds(record: UserSession) -> int:
    """How long this device may open its own copies without asking. Never beyond the session."""
    if record.is_shared_device or record.method == SessionMethod.RECOVERY:
        return 0
    left = int((expires_at(record) - timezone.now()).total_seconds())
    return max(0, min(installation.offline_seconds(), left))


def _proved_at(claims: oidc.Claims, now: datetime) -> datetime | None:
    """A provider that remembers the person signs them in without asking. That proves nothing."""
    if claims.auth_time is None:
        return None
    return min(now, datetime.fromtimestamp(claims.auth_time, tz=UTC))


def _keep_provider_session(session: SessionBase, record: UserSession, claims: oidc.Claims) -> None:
    record.oidc_session_id = claims.session_id
    # The ID token serves only to end the provider's session. It never leaves the server
    # except in that one redirect.
    session[_ID_TOKEN] = claims.id_token


def _set_expiry(session: SessionBase, record: UserSession, now: datetime) -> None:
    session.set_expiry(int((expires_at(record) - now).total_seconds()))
