"""What an operator does when nobody can sign in the usual way. Only commands call the first part.

There is no page to ask for a recovery link. In OIDC-only mode the link is the one way around the
provider, it exists only while an operator needs it, and it works once.
"""

import hashlib
import logging
import secrets
from datetime import timedelta

from django.conf import settings
from django.db import transaction
from django.http import HttpRequest
from django.utils import timezone

from apps.garages.services import ensure_personal_garage

from . import sessions
from .authentication import RecoveryLinkInvalid
from .models import OidcIdentity, RecoveryToken, SessionMethod, User

logger = logging.getLogger(__name__)

LINK_MINUTES = 15


class RecoveryRefused(Exception):
    """The command changed nothing. The message says why."""


def find_account(username: str) -> User:
    user = User.objects.filter(username__iexact=username).first()
    if user is None:
        raise RecoveryRefused(f"No account is named “{username}”.")
    return user


@transaction.atomic
def create_link(user: User) -> str:
    """Return a new sign-in link for an administrator. It replaces the account's earlier links."""
    if not user.is_administrator:
        raise RecoveryRefused(f"“{user.username}” is not an administrator.")
    if not user.can_sign_in:
        raise RecoveryRefused(f"“{user.username}” is turned off or has expired.")
    user.recovery_tokens.all().delete()
    token = secrets.token_urlsafe(32)
    RecoveryToken.objects.create(
        user=user,
        token_hash=_hash(token),
        expires_at=timezone.now() + timedelta(minutes=LINK_MINUTES),
    )
    logger.info("recovery.link_created user=%s", user.pk)
    return f"{settings.PUBLIC_ORIGIN}/auth/recovery?token={token}"


@transaction.atomic
def temporary_administrator(username: str, hours: int) -> User:
    """Create an administrator that stops working by itself, or renew one of that name."""
    expires_at = timezone.now() + timedelta(hours=hours)
    user = User.objects.select_for_update().filter(username__iexact=username).first()
    if user is None:
        user = User(
            username=User.normalize_username(username),
            display_name="Temporary administrator",
            is_staff=True,
            is_superuser=True,
        )
        user.set_password(None)
    elif user.expires_at is None or not user.is_administrator:
        raise RecoveryRefused(f"“{user.username}” is a permanent account. Choose another name.")
    user.expires_at = expires_at
    user.is_active = True
    user.full_clean()
    user.save()
    ensure_personal_garage(user)
    logger.info("recovery.temporary_administrator user=%s", user.pk)
    return user


def redeem(request: HttpRequest, token: str) -> User:
    """Use up a link and sign its administrator in."""
    with transaction.atomic():
        link = (
            RecoveryToken.objects.select_for_update(of=("self",))
            .select_related("user")
            .filter(token_hash=_hash(token), used_at=None, expires_at__gt=timezone.now())
            .first()
        )
        if link is None or not link.user.is_administrator or not link.user.can_sign_in:
            logger.warning("recovery.refused")
            raise RecoveryLinkInvalid
        link.used_at = timezone.now()
        link.save(update_fields=["used_at"])
        user = link.user
        ensure_personal_garage(user)
        sessions.establish(request, user, SessionMethod.RECOVERY)
    logger.info("recovery.used user=%s", user.pk)
    return user


@transaction.atomic
def link_identity(user: User, issuer: str, subject: str, *, move: bool) -> User | None:
    """Let a provider identity open [user]. Return the account it was taken from, if any."""
    identity = (
        OidcIdentity.objects.select_for_update(of=("self",))
        .select_related("user")
        .filter(issuer=issuer, subject=subject)
        .first()
    )
    if identity is None:
        identity = OidcIdentity(user=user, issuer=issuer, subject=subject)
        identity.full_clean()
        identity.save()
        logger.info("identity.linked user=%s", user.pk)
        return None
    before = identity.user
    if before.pk == user.pk:
        raise RecoveryRefused(f"That identity already opens “{user.username}”.")
    if not move:
        raise RecoveryRefused(
            f"That identity opens “{before.username}”. Add --move to take it from that account."
        )
    identity.user = user
    identity.save(update_fields=["user"])
    sessions.revoke_identity(issuer, subject)
    logger.info("identity.moved from=%s to=%s", before.pk, user.pk)
    return before


@transaction.atomic
def unlink_identity(user: User, issuer: str, subject: str) -> None:
    removed, _ = user.oidc_identities.filter(issuer=issuer, subject=subject).delete()
    if not removed:
        raise RecoveryRefused(f"That identity does not open “{user.username}”.")
    sessions.revoke_identity(issuer, subject)
    logger.info("identity.unlinked user=%s", user.pk)


@transaction.atomic
def revoke_sessions(user: User | None) -> int:
    """End the sessions of one account or of everybody, and void unused recovery links."""
    links = user.recovery_tokens.all() if user else RecoveryToken.objects.all()
    links.delete()
    count = sessions.revoke_all(user)
    logger.info("sessions.revoked user=%s count=%d", user.pk if user else "everybody", count)
    return count


def _hash(token: str) -> str:
    # The token is 256 random bits, so a slow password hash would add nothing.
    return hashlib.sha256(token.encode()).hexdigest()
