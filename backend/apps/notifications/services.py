"""What people choose to hear about."""

import secrets
from base64 import b32encode
from typing import Any
from uuid import UUID

from django.db import transaction
from django.utils import timezone
from rest_framework import status
from rest_framework.exceptions import APIException, ValidationError

from apps.accounts.models import User
from apps.analytics.distance import resolve_zone
from apps.operations import installation
from apps.vehicles.models import Vehicle

from .models import NotificationPreferences, VehicleSubscription


class NtfyUnavailable(APIException):
    status_code = status.HTTP_409_CONFLICT
    default_code = "ntfy_unavailable"
    default_detail = "This installation does not send messages with ntfy."


def described(user: User) -> dict[str, Any]:
    """Everything the app shows. Reading never writes, so nobody has a row by looking."""
    kept = NotificationPreferences.objects.filter(user=user).first()
    chosen = kept or NotificationPreferences(user=user)
    offer = installation.current()
    available = offer.ntfy_enabled and bool(offer.ntfy_server)
    followed = VehicleSubscription.objects.filter(
        user=user, vehicle__garage__memberships__user=user
    )
    return {
        "count_in_app": chosen.count_in_app,
        "all_vehicles": chosen.all_vehicles,
        "vehicle_ids": list(followed.order_by("pk").values_list("vehicle_id", flat=True)),
        "odometer_days": chosen.odometer_days,
        "odometer_from": chosen.odometer_from,
        "ntfy_available": available,
        "ntfy_server": offer.ntfy_server if available else "",
        "ntfy_enabled": chosen.ntfy_enabled,
        "ntfy_topic": chosen.ntfy_topic if chosen.ntfy_enabled else "",
        "ntfy_failing": available and chosen.ntfy_enabled and chosen.failures > 0,
        "language": chosen.language,
        "time_zone": chosen.time_zone,
    }


@transaction.atomic
def change(user: User, data: dict[str, Any]) -> None:
    """Save only what was sent, so that two devices never undo each other's choices."""
    chosen = _locked(user)
    for name in ("count_in_app", "all_vehicles", "language"):
        if name in data:
            setattr(chosen, name, data[name])
    if "time_zone" in data:
        chosen.time_zone, _ = resolve_zone(data["time_zone"])
    if "vehicle_ids" in data:
        _follow(user, data["vehicle_ids"])
    if data.get("ntfy_enabled", chosen.ntfy_enabled) != chosen.ntfy_enabled:
        _switch(chosen, on=data["ntfy_enabled"])
    if "odometer_days" in data and data["odometer_days"] != chosen.odometer_days:
        chosen.odometer_days = data["odometer_days"]
        _, zone = resolve_zone(chosen.time_zone)
        today = timezone.now().astimezone(zone).date()
        chosen.odometer_from = None if chosen.odometer_days is None else today
        chosen.odometer_asked = None
    chosen.save()


@transaction.atomic
def replace_topic(user: User) -> None:
    """For a topic that somebody else got to know. Nothing goes to the old one any more."""
    chosen = _locked(user)
    if not chosen.ntfy_enabled:
        raise ValidationError({"ntfy_enabled": ["Turn messages on first."]})
    chosen.ntfy_topic = _new_topic()
    chosen.save()


def _locked(user: User) -> NotificationPreferences:
    NotificationPreferences.objects.get_or_create(user=user)
    return NotificationPreferences.objects.select_for_update().get(user=user)


def _switch(chosen: NotificationPreferences, *, on: bool) -> None:
    offer = installation.current()
    if on and not (offer.ntfy_enabled and offer.ntfy_server):
        raise NtfyUnavailable
    chosen.ntfy_enabled = on
    chosen.ntfy_topic = chosen.ntfy_topic or _new_topic()
    chosen.failures, chosen.retry_at = 0, None


def _new_topic() -> str:
    """80 random bits, in letters that are easy to type. The prefix lets an ntfy server allow only
    these topics to its Odometrix user."""
    return "odometrix_" + b32encode(secrets.token_bytes(10)).decode().lower()


def _follow(user: User, vehicle_ids: list[UUID]) -> None:
    wanted = set(vehicle_ids)
    own = Vehicle.objects.filter(garage__memberships__user=user, pk__in=wanted)
    if own.count() != len(wanted):
        # The same answer for a stranger's vehicle as for one that does not exist.
        raise ValidationError({"vehicle_ids": ["Choose vehicles of your garage."]})
    VehicleSubscription.objects.filter(user=user).exclude(vehicle__in=wanted).delete()
    VehicleSubscription.objects.bulk_create(
        [VehicleSubscription(user=user, vehicle_id=pk) for pk in wanted], ignore_conflicts=True
    )
