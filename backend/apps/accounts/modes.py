from django.conf import settings
from django.db import models


class AuthMode(models.TextChoices):
    LOCAL = "local"
    HYBRID = "hybrid"
    OIDC = "oidc"


def current() -> AuthMode:
    return AuthMode(settings.AUTH_MODE)


def allows_passwords() -> bool:
    return current() is not AuthMode.OIDC


def allows_oidc() -> bool:
    return current() is not AuthMode.LOCAL
