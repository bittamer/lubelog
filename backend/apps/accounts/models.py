import uuid
from typing import Any, ClassVar

from django.contrib.auth.models import AbstractBaseUser, BaseUserManager, PermissionsMixin
from django.contrib.auth.validators import UnicodeUsernameValidator
from django.db import models
from django.db.models.functions import Lower
from django.utils import timezone


class UserManager(BaseUserManager["User"]):
    def get_by_natural_key(self, username: str | None) -> "User":
        """Phones like to capitalize the first letter, so case does not matter at sign-in."""
        return self.get(username__iexact=username)

    def create_user(self, username: str, password: str | None = None, **fields: Any) -> "User":
        """Create an account. Without a password it cannot sign in with one."""
        user = self.model(username=self.model.normalize_username(username), **fields)
        user.set_password(password)
        user.save(using=self._db)
        return user

    def create_superuser(self, username: str, password: str | None = None, **fields: Any) -> "User":
        return self.create_user(username, password, is_staff=True, is_superuser=True, **fields)


class User(AbstractBaseUser, PermissionsMixin):
    """One person's account, however they sign in.

    Provider identities and garage membership point here from their own tables. Email is display
    data and never identifies anyone. Administrators run the installation. That grants no access to
    another person's vehicles.
    """

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    username = models.CharField(
        max_length=150, unique=True, validators=[UnicodeUsernameValidator()]
    )
    display_name = models.CharField(max_length=150, blank=True)
    email = models.EmailField(blank=True)
    is_active = models.BooleanField(default=True)
    is_staff = models.BooleanField(default=False)
    # Only a temporary administrator has an end. Nothing opens the account afterwards.
    expires_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    objects = UserManager()

    USERNAME_FIELD = "username"

    class Meta:
        constraints: ClassVar = [
            models.UniqueConstraint(Lower("username"), name="accounts_user_username_ci"),
        ]

    def __str__(self) -> str:
        return self.username

    @property
    def is_administrator(self) -> bool:
        return self.is_superuser

    @property
    def can_sign_in(self) -> bool:
        return self.is_active and (self.expires_at is None or self.expires_at > timezone.now())


class OidcIdentity(models.Model):
    """The provider account that opens a user's account.

    Issuer and subject never change for a person. Names and email addresses do, and can pass to
    somebody else, so they stay out of this table and never link anything.
    """

    user = models.ForeignKey(User, on_delete=models.CASCADE, related_name="oidc_identities")
    issuer = models.CharField(max_length=255)
    subject = models.CharField(max_length=255)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints: ClassVar = [
            models.UniqueConstraint(
                fields=("issuer", "subject"), name="accounts_oidcidentity_issuer_subject"
            ),
        ]

    def __str__(self) -> str:
        return f"{self.subject} at {self.issuer}"


class SessionMethod(models.TextChoices):
    """How the person proved who they are."""

    PASSWORD = "password"  # noqa: S105
    OIDC = "oidc"
    RECOVERY = "recovery"


class UserSession(models.Model):
    """One signed-in browser, and the only record of its limits and its latest proof.

    Django's session row holds the data behind the cookie. Without a row here it is not trusted.
    The session key opens the account, so it never leaves the server. Clients use the id.
    """

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    session_key = models.CharField(max_length=40, unique=True)
    user = models.ForeignKey(User, on_delete=models.CASCADE, related_name="sessions")
    method = models.CharField(max_length=10, choices=SessionMethod.choices)
    is_shared_device = models.BooleanField(default=False)
    device_label = models.CharField(max_length=60, blank=True)
    # Empty unless the identity provider opened the session.
    oidc_issuer = models.CharField(max_length=255, blank=True)
    oidc_subject = models.CharField(max_length=255, blank=True)
    oidc_session_id = models.CharField(max_length=255, blank=True)
    established_at = models.DateTimeField()
    # Null when the provider did not say when it last checked who this is.
    reauthenticated_at = models.DateTimeField(null=True, blank=True)
    last_seen_at = models.DateTimeField()
    expires_at = models.DateTimeField(db_index=True)

    class Meta:
        ordering: ClassVar = ["-last_seen_at", "pk"]
        indexes: ClassVar = [
            models.Index(fields=("oidc_issuer", "oidc_subject"), name="accounts_session_identity"),
        ]

    def __str__(self) -> str:
        return f"{self.user} on {self.device_label or 'an unknown device'}"


class RecoveryToken(models.Model):
    """A sign-in link an operator made for one administrator. Only its hash is stored."""

    user = models.ForeignKey(User, on_delete=models.CASCADE, related_name="recovery_tokens")
    token_hash = models.CharField(max_length=64, unique=True)
    created_at = models.DateTimeField(auto_now_add=True)
    expires_at = models.DateTimeField()
    used_at = models.DateTimeField(null=True, blank=True)

    def __str__(self) -> str:
        return f"Recovery link for {self.user}"
