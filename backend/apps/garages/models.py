import uuid
from typing import ClassVar

from django.conf import settings
from django.db import models
from django.db.models import F, Q

from apps.accounts.models import User

from .currencies import validate_currency


class Role(models.TextChoices):
    OWNER = "owner"
    MEMBER = "member"
    VIEWER = "viewer"


class GarageQuerySet(models.QuerySet["Garage"]):
    def visible_to(self, user: User) -> "GarageQuerySet":
        """Garages the user belongs to, each with the user's own role as my_role.

        Membership is the only way in. Running the installation is not one.
        """
        return self.filter(memberships__user=user).annotate(my_role=F("memberships__role"))


class Garage(models.Model):
    """Vehicles owned as a group. Create one through services, which also gives it an owner."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    name = models.CharField(max_length=80, default="My garage")
    currency = models.CharField(max_length=3, default="IDR", validators=[validate_currency])
    # Set for good by the first monetary record. See docs/adr/0012-garage-currency.md.
    currency_locked = models.BooleanField(default=False)
    # Unique, so simultaneous sign-ins cannot give one account two personal garages.
    personal_owner = models.OneToOneField(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        editable=False,
        on_delete=models.PROTECT,
        related_name="personal_garage",
    )
    is_personal = models.GeneratedField(
        expression=Q(personal_owner__isnull=False),
        output_field=models.BooleanField(),
        db_persist=True,
    )
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    objects = GarageQuerySet.as_manager()

    class Meta:
        constraints: ClassVar = [
            models.CheckConstraint(
                condition=Q(currency__regex=r"^[A-Z]{3}$"), name="garages_garage_currency_code"
            ),
        ]

    def __str__(self) -> str:
        return self.name


class GarageMembership(models.Model):
    """What one person may do in one garage."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    garage = models.ForeignKey(Garage, on_delete=models.CASCADE, related_name="memberships")
    # Deleting an account must first settle what happens to its garages.
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.PROTECT, related_name="garage_memberships"
    )
    role = models.CharField(max_length=6, choices=Role.choices)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints: ClassVar = [
            models.UniqueConstraint(fields=("garage", "user"), name="garages_one_role_per_user"),
            models.UniqueConstraint(
                fields=("garage",), condition=Q(role="owner"), name="garages_one_owner_per_garage"
            ),
            models.CheckConstraint(
                condition=Q(role__in=("owner", "member", "viewer")), name="garages_known_role"
            ),
        ]

    def __str__(self) -> str:
        return f"{self.user_id} is {self.role} of {self.garage_id}"
