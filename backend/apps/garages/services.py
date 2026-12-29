"""Garage operations shared by sign-in, the API and operator commands."""

from django.db import transaction
from rest_framework import status
from rest_framework.exceptions import APIException, PermissionDenied

from apps.accounts.models import User

from .models import Garage, GarageMembership, Role


class CurrencyLocked(APIException):
    status_code = status.HTTP_409_CONFLICT
    default_code = "currency_locked"
    default_detail = "The currency cannot change after the first recorded amount."


def ensure_personal_garage(user: User) -> Garage:
    """Return the user's personal garage, creating it on the first call.

    Every way of signing in or creating an account calls this. Simultaneous calls are safe: the
    unique personal_owner makes the later one wait, then find the garage and its owner together.
    """
    with transaction.atomic():
        garage, created = Garage.objects.get_or_create(personal_owner=user)
        if created:
            GarageMembership.objects.create(garage=garage, user=user, role=Role.OWNER)
    return garage


def update_garage(
    garage: Garage, *, actor: User, name: str | None = None, currency: str | None = None
) -> None:
    """Change the garage's settings as its owner. None leaves a setting alone."""
    with transaction.atomic():
        # Whatever saves the first monetary record takes this lock too, so the currency cannot
        # change underneath it.
        current = Garage.objects.select_for_update().get(pk=garage.pk)
        if not current.memberships.filter(user=actor, role=Role.OWNER).exists():
            raise PermissionDenied("Only the garage's owner can change its settings.")
        if currency is not None and currency != current.currency:
            if current.currency_locked:
                raise CurrencyLocked
            current.currency = currency
        if name is not None:
            current.name = name
        current.save()
