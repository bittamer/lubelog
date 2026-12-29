"""Account operations shared by the API and operator commands."""

import logging
import re
import secrets
from collections.abc import Collection
from contextlib import suppress

from django.conf import settings
from django.contrib.auth import authenticate, password_validation
from django.contrib.auth.hashers import check_password
from django.core.exceptions import ValidationError
from django.db import connection, transaction
from django.http import HttpRequest
from rest_framework.exceptions import ValidationError as InvalidField

from apps.garages.services import ensure_personal_garage
from apps.operations import installation

from . import modes, oidc, recovery, sessions
from .authentication import (
    InvalidCredentials,
    NoPassword,
    OidcSignInDisabled,
    PasswordSignInDisabled,
    ProviderNotLinked,
)
from .models import OidcIdentity, SessionMethod, User

logger = logging.getLogger(__name__)

_ACCOUNT_LOCK = 0x4F4458  # "ODX"


class AdministratorExists(Exception):
    def __init__(self, username: str) -> None:
        super().__init__(username)
        self.username = username


def sign_in_with_password(
    request: HttpRequest, username: str, password: str, *, shared_device: bool = False
) -> User:
    if not modes.allows_passwords():
        raise PasswordSignInDisabled
    user = authenticate(request, username=username, password=password)
    if user is None:
        raise InvalidCredentials
    ensure_personal_garage(user)
    sessions.establish(request, user, SessionMethod.PASSWORD, shared_device=shared_device)
    return user


def sign_in_with_provider(request: HttpRequest, visit: oidc.Visit) -> User:
    """Finish a provider sign-in, or raise oidc.Refused."""
    claims = oidc.finish(request, visit)
    _check_group(claims)
    user = _account_for(claims)
    if not user.can_sign_in:
        raise oidc.Refused(oidc.Reason.ACCOUNT_DISABLED)
    _refresh_profile(user, claims)
    ensure_personal_garage(user)
    sessions.establish(
        request, user, SessionMethod.OIDC, shared_device=visit.shared_device, claims=claims
    )
    return user


def _check_group(claims: oidc.Claims) -> None:
    if (group := settings.OIDC_ALLOWED_GROUP) and group not in claims.groups:
        # Groups the person kept back at the consent screen are missing too, so this refuses them.
        raise oidc.Refused(oidc.Reason.NOT_ALLOWED)


# Proving again who is signed in


def has_password(user: User) -> bool:
    """Whether this account can use a password on this installation."""
    return modes.allows_passwords() and user.has_usable_password()


def has_provider(user: User) -> bool:
    """Whether the installation's identity provider opens this account."""
    return modes.allows_oidc() and user.oidc_identities.filter(issuer=settings.OIDC_ISSUER).exists()


def confirm_with_password(request: HttpRequest, user: User, password: str) -> None:
    if not modes.allows_passwords():
        raise PasswordSignInDisabled
    # Not user.check_password(), which may store a stronger hash and so end every session.
    if not check_password(password, user.password):
        raise InvalidCredentials
    sessions.record_proof(request)


def start_confirmation(request: HttpRequest, user: User, return_to: str) -> str:
    """Return the provider's address, where the person has to sign in again."""
    if not modes.allows_oidc():
        raise OidcSignInDisabled
    if not has_provider(user):
        raise ProviderNotLinked
    return oidc.start(request, return_to, confirms=str(user.pk))


def confirm_with_provider(request: HttpRequest, visit: oidc.Visit) -> None:
    """Accept proof from the signed-in account only. It never signs in or creates another one."""
    if visit.confirms != str(request.user.pk):
        raise oidc.Refused(oidc.Reason.INVALID_STATE, "somebody else is signed in now")
    claims = oidc.finish(request, visit)
    user = _linked_user(claims)
    if user is None or user.pk != request.user.pk:
        raise oidc.Refused(oidc.Reason.DIFFERENT_ACCOUNT)
    _check_group(claims)
    sessions.record_proof(request, claims)


def change_password(request: HttpRequest, user: User, new: str, *, revoke_others: bool) -> None:
    if not modes.allows_passwords():
        raise PasswordSignInDisabled
    if not user.has_usable_password():
        raise NoPassword
    sessions.require_recent_authentication(request)
    try:
        password_validation.validate_password(new, user)
    except ValidationError as error:
        raise InvalidField({"new_password": error.messages}) from error
    with transaction.atomic():
        user.set_password(new)
        user.save(update_fields=["password"])
        sessions.password_changed(request, user, revoke_others=revoke_others)


def _account_for(claims: oidc.Claims) -> User:
    """Return the account for this issuer and subject, creating it on the first sign-in."""
    if user := _linked_user(claims):
        return user
    with transaction.atomic():
        _lock_account_creation()
        # A parallel first sign-in may have finished while this one waited.
        if user := _linked_user(claims):
            return user
        if not installation.provider_may_add_people():
            raise oidc.Refused(oidc.Reason.REGISTRATION_CLOSED)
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
    """A temporary administrator does not count. It only helps to get back in."""
    permanent = User.objects.filter(is_superuser=True, expires_at=None)
    if existing := permanent.order_by("created_at").first():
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
        _open_account(user, password, oidc_subject)
        ensure_personal_garage(user)
        return user


def _open_account(user: User, password: str | None, oidc_subject: str) -> None:
    """Save a new account with the ways to sign in it starts with."""
    if password is not None:
        password_validation.validate_password(password, user)
    user.set_password(password)
    user.full_clean()
    user.save()
    if oidc_subject:
        identity = OidcIdentity(user=user, issuer=settings.OIDC_ISSUER, subject=oidc_subject)
        identity.full_clean()  # Refuses a subject that already opens another account.
        identity.save()


# What administrators do at /admin/. Nothing here gives an existing account another way in, because
# that would open its garage to them.


@transaction.atomic
def add_account(user: User, *, password: str | None, oidc_subject: str = "") -> None:
    """Save an account an administrator filled in. Its garage follows at the first sign-in."""
    _lock_account_creation()
    user.is_staff = user.is_superuser
    _open_account(user, password, oidc_subject)
    logger.info("account.added user=%s administrator=%s", user.pk, user.is_administrator)


@transaction.atomic
def change_account(user: User, changed: Collection[str]) -> None:
    """Save the named fields. Turning an account off ends its sessions and recovery links."""
    fields = set(changed)
    if "is_superuser" in fields:
        user.is_staff = user.is_superuser
        fields.add("is_staff")
    user.save(update_fields=fields)
    if "is_active" in fields and not user.is_active:
        recovery.revoke_sessions(user)
    logger.info("account.changed user=%s fields=%s", user.pk, ",".join(sorted(fields)))


def is_last_administrator(user: User) -> bool:
    """Whether no other account administers the installation. A temporary one does not count.

    Call it in the transaction that changes the account. Another change then waits for that one.
    """
    _lock_account_creation()
    permanent = User.objects.filter(is_superuser=True, is_active=True, expires_at=None)
    return permanent.filter(pk=user.pk).exists() and not permanent.exclude(pk=user.pk).exists()
