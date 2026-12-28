import hashlib
import secrets
import uuid
from datetime import timedelta

from django.conf import settings
from django.contrib.auth.models import User
from django.db import IntegrityError, transaction
from django.utils import timezone

from .models import Garage, Identity, RecoveryGrant
from .provider import Claims, ProviderError


def check_allowed(claims: Claims) -> None:
    allowed = settings.OIDC_ALLOWED_GROUPS
    if allowed and not (allowed & claims.groups):
        raise ProviderError("not_allowed")


def resolve_user(claims: Claims) -> User:
    """Find or provision the account for issuer and subject. Email is never used for matching."""
    try:
        identity = _update_identity(claims)
    except Identity.DoesNotExist:
        try:
            with transaction.atomic():
                user = User(username=f"user-{uuid.uuid4()}")
                user.set_unusable_password()
                user.save()
                Garage.objects.create(owner=user, name="My garage")
                Identity.objects.create(user=user, issuer=claims.issuer, subject=claims.subject)
        except IntegrityError:
            pass  # A parallel first sign-in created the identity and this attempt rolled back.
        identity = _update_identity(claims)
    if not identity.user.is_active:
        raise ProviderError("account_disabled")
    return identity.user


def _update_identity(claims: Claims) -> Identity:
    identity = Identity.objects.select_related("user").get(
        issuer=claims.issuer, subject=claims.subject
    )
    identity.display_name = claims.display_name[:255]
    identity.email = claims.email[:254]
    identity.last_login_at = timezone.now()
    identity.save()
    return identity


def _hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def create_recovery_link(user: User, minutes: int) -> str:
    token = secrets.token_urlsafe(32)
    RecoveryGrant.objects.create(
        user=user,
        token_hash=_hash(token),
        expires_at=timezone.now() + timedelta(minutes=minutes),
    )
    # A fragment never reaches the server, a proxy log or a Referer header.
    return f"{settings.PUBLIC_ORIGIN}/recover#{token}"


def redeem_recovery_token(token: str) -> User | None:
    now = timezone.now()
    grants = RecoveryGrant.objects.filter(token_hash=_hash(token), user__is_active=True)
    # The conditional update makes the link single-use under concurrent requests.
    if not grants.filter(used_at=None, expires_at__gt=now).update(used_at=now):
        return None
    return grants.get().user
