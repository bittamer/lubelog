"""Vehicle operations. Each one checks the garage's owner and changes a freshly locked row."""

from typing import Any
from uuid import UUID

from django.core.files.base import ContentFile
from django.core.files.uploadedfile import UploadedFile
from django.db import transaction
from django.http import HttpRequest
from django.utils import timezone
from rest_framework.exceptions import NotFound, PermissionDenied, ValidationError

from apps.accounts.models import User
from apps.accounts.sessions import require_recent_authentication
from apps.attachments.services import remove_attachments_of
from apps.garages.models import Garage, GarageMembership, Role

from .models import Vehicle
from .photos import clean_photo


def require_owner(garage_id: UUID, actor: User) -> None:
    if not GarageMembership.objects.filter(
        garage_id=garage_id, user=actor, role=Role.OWNER
    ).exists():
        raise PermissionDenied("Only the garage's owner can manage its vehicles.")


@transaction.atomic
def create_vehicle(
    garage: Garage, *, actor: User, submission_id: UUID | None = None, **fields: Any
) -> Vehicle:
    """Add a vehicle, or return the one an earlier request with this submission_id added."""
    require_owner(garage.pk, actor)
    vehicle = Vehicle(garage=garage, submission_id=submission_id)
    _apply(vehicle, garage, fields)
    if submission_id is None:
        vehicle.save()
        return vehicle
    names = [*fields, "purchase_currency", "sale_currency"]
    saved, _ = Vehicle.objects.get_or_create(
        garage=garage,
        submission_id=submission_id,
        defaults={name: getattr(vehicle, name) for name in names},
    )
    return saved


@transaction.atomic
def update_vehicle(vehicle: Vehicle, *, actor: User, **fields: Any) -> Vehicle:
    current = _locked(vehicle, actor)
    _apply(current, current.garage, fields)
    current.save()
    return current


@transaction.atomic
def set_archived(vehicle: Vehicle, *, actor: User, archived: bool) -> Vehicle:
    """Hide a vehicle from active use or bring it back. Everything it holds stays."""
    current = _locked(vehicle, actor)
    if current.is_archived != archived:
        current.archived_at = timezone.now() if archived else None
        current.save(update_fields=["archived_at", "updated_at"])
    return current


def replace_photo(vehicle: Vehicle, *, actor: User, upload: "UploadedFile[Any]") -> Vehicle:
    content = ContentFile(clean_photo(upload))
    with transaction.atomic():
        current = _locked(vehicle, actor)
        old = current.photo.name
        current.photo.save("", content, save=False)
        try:
            current.save(update_fields=["photo", "updated_at"])
        except Exception:
            current.photo.storage.delete(current.photo.name)
            raise
        _delete_after_commit(current, old)
    return current


@transaction.atomic
def remove_photo(vehicle: Vehicle, *, actor: User) -> Vehicle:
    current = _locked(vehicle, actor)
    if old := current.photo.name:
        current.photo = ""
        current.save(update_fields=["photo", "updated_at"])
        _delete_after_commit(current, old)
    return current


def delete_vehicle(vehicle: Vehicle, *, actor: User, request: HttpRequest) -> None:
    """Remove a vehicle for good, with its records, reminders, attachments and photo.

    Without recent proof nothing changes. Whatever else later belongs to a vehicle has to go
    here too.
    """
    require_owner(vehicle.garage_id, actor)
    require_recent_authentication(request)
    with transaction.atomic():
        current = _locked(vehicle, actor)
        photo = current.photo.name
        remove_attachments_of(current)
        current.reminders.all().delete()
        current.schedules.all().delete()
        current.records.all().delete()
        current.delete()
        _delete_after_commit(current, photo)


def _locked(vehicle: Vehicle, actor: User) -> Vehicle:
    require_owner(vehicle.garage_id, actor)
    rows = Vehicle.objects.select_for_update(of=("self",)).select_related("garage")
    current = rows.filter(pk=vehicle.pk).first()
    if current is None:  # Deleted since the request found it.
        raise NotFound
    return current


def _apply(vehicle: Vehicle, garage: Garage, fields: dict[str, Any]) -> None:
    for deal in ("purchase", "sale"):
        price = f"{deal}_price"
        if price in fields and fields[price] != getattr(vehicle, price):
            currency = "" if fields[price] is None else garage.currency
            setattr(vehicle, f"{deal}_currency", currency)
    for name, value in fields.items():
        setattr(vehicle, name, value)
    if vehicle.purchased_at and vehicle.sold_at and vehicle.sold_at < vehicle.purchased_at:
        raise ValidationError({"sold_at": ["The sale cannot come before the purchase."]})


def _delete_after_commit(vehicle: Vehicle, name: str | None) -> None:
    # A rolled back change still needs the old file.
    if name:
        storage = vehicle.photo.storage
        transaction.on_commit(lambda: storage.delete(name))
