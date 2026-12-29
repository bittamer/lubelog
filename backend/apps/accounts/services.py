"""Account operations shared by the API and operator commands."""

from django.contrib.auth import authenticate, password_validation
from django.db import connection, transaction
from django.http import HttpRequest

from apps.garages.services import ensure_personal_garage

from . import modes, sessions
from .authentication import InvalidCredentials, PasswordSignInDisabled
from .models import User

_BOOTSTRAP_LOCK = 0x4F4458  # "ODX"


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


def refuse_second_administrator() -> None:
    if existing := User.objects.filter(is_superuser=True).order_by("created_at").first():
        raise AdministratorExists(existing.username)


def bootstrap_administrator(
    *, username: str, password: str | None, display_name: str = "", email: str = ""
) -> User:
    """Create the first administrator, once. An existing account is never changed or promoted."""
    with transaction.atomic():
        with connection.cursor() as cursor:
            # Held until commit, so two operators cannot both find an empty installation.
            cursor.execute("SELECT pg_advisory_xact_lock(%s)", [_BOOTSTRAP_LOCK])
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
        ensure_personal_garage(user)
        return user
