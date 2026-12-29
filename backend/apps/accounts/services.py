"""Account operations shared by the API and operator commands."""

import re
import secrets
from contextlib import suppress

from django.conf import settings
from django.contrib.auth import authenticate, password_validation
from django.core.exceptions import ValidationError
from django.db import connection, transaction
from django.http import HttpRequest

from apps.garages.services import ensure_personal_garage

from . import modes, oidc, sessions
from .authentication import InvalidCredentials, PasswordSignInDisabled
from .models import OidcIdentity, User

_ACCOUNT_LOCK = 0x4F4458  # "ODX"


class AdministratorExists(Exception):
    def __init__(self, username: str) -> None:
        super().__init__(username)
        self.username = username


def sign_in_with_password(request: HttpRequest, username: str, password: str) -> User:
    if not modes.allows_passwords():
        raise PasswordSignInDisabled
    user = authenticate(request, username=username, password=password)
    if user is None:
        raise InvalidCredentials
    ensure_personal_garage(user)
    sessions.establish(request, user, sessions.Method.PASSWORD)
    return user


def sign_in_with_provider(request: HttpRequest) -> str:
    """Finish a provider sign-in. Return where the person was going, or raise oidc.Refused."""
    if not modes.allows_oidc():
        raise oidc.Refused(oidc.Reason.INVALID_STATE, "the installation switched to local mode")
    claims, return_to = oidc.finish(request)
    if (group := settings.OIDC_ALLOWED_GROUP) and group not in claims.groups:
        # Groups the person kept back at the consent screen are missing too, so this refuses them.
        raise oidc.Refused(oidc.Reason.NOT_ALLOWED)
    user = _account_for(claims)
    if not user.is_active:
        raise oidc.Refused(oidc.Reason.ACCOUNT_DISABLED)
    _refresh_profile(user, claims)
    ensure_personal_garage(user)
    sessions.establish(request, user, sessions.Method.OIDC, claims)
    return return_to


def _account_for(claims: oidc.Claims) -> User:
    """Return the account for this issuer and subject, creating it on the first sign-in."""
    if user := _linked_user(claims):
        return user
    with transaction.atomic():
        _lock_account_creation()
        # A parallel first sign-in may have finished while this one waited.
        if user := _linked_user(claims):
            return user
        user = User.objects.create_user(_free_username(claims.username))
        OidcIdentity.objects.create(user=user, issuer=claims.issuer, subject=claims.subject)
        ensure_personal_garage(user)
        return user


def _linked_user(claims: oidc.Claims) -> User | None:
    identity = (
        OidcIdentity.objects.select_related("user")
        .filter(issuer=claims.issuer, subject=claims.subject)
        .first()
    )
    return identity.user if identity else None


def _refresh_profile(user: User, claims: oidc.Claims) -> None:
    """Follow name and email changes at the provider. A withheld value erases nothing."""
    user.display_name = claims.display_name[:150] or user.display_name
    if claims.email:
        with suppress(ValidationError):
            user.email = User._meta.get_field("email").clean(claims.email, user)
    user.save(update_fields=["display_name", "email"])


def _free_username(preferred: str) -> str:
    """The provider's username if it is valid and unused here, or one with a random ending."""
    base = re.sub(r"[^\w.@+-]", "", User.normalize_username(preferred))[:140] or "user"
    name = base
    while User.objects.filter(username__iexact=name).exists():
        name = f"{base}-{secrets.token_hex(3)}"
    return name


def _lock_account_creation() -> None:
    """Make other account creations wait until this transaction commits."""
    with connection.cursor() as cursor:
        cursor.execute("SELECT pg_advisory_xact_lock(%s)", [_ACCOUNT_LOCK])


def refuse_second_administrator() -> None:
    if existing := User.objects.filter(is_superuser=True).order_by("created_at").first():
        raise AdministratorExists(existing.username)


def bootstrap_administrator(
    *,
    username: str,
    password: str | None,
    display_name: str = "",
    email: str = "",
    oidc_subject: str = "",
) -> User:
    """Create the first administrator, once. An existing account is never changed or promoted."""
    with transaction.atomic():
        _lock_account_creation()  # Two operators cannot both find an empty installation.
        refuse_second_administrator()
        user = User(
            username=User.normalize_username(username),
            display_name=display_name,
            email=email,
            is_staff=True,
            is_superuser=True,
        )
        if password is not None:
            password_validation.validate_password(password, user)
        user.set_password(password)
        user.full_clean()
        user.save()
        if oidc_subject:
            identity = OidcIdentity(user=user, issuer=settings.OIDC_ISSUER, subject=oidc_subject)
            identity.full_clean()  # Refuses a subject that already opens another account.
            identity.save()
        ensure_personal_garage(user)
        return user
