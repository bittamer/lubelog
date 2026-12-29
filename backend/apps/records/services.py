"""Record operations. Saving the same submission again returns what the first one saved."""

from collections import Counter
from datetime import datetime
from decimal import Decimal
from typing import Any
from uuid import UUID
from zoneinfo import ZoneInfo

from django.db import IntegrityError, transaction
from django.utils import timezone
from rest_framework import status
from rest_framework.exceptions import APIException, NotFound, PermissionDenied

from apps.accounts.models import User
from apps.garages.models import Garage, GarageMembership, Role

from .models import MeterChange, ReadingDetail, ReadingUnit, Record, RecordType


class SubmissionConflict(APIException):
    status_code = status.HTTP_409_CONFLICT
    default_code = "conflict"
    default_detail = "This client_id already belongs to a different record. Nothing changed."


class VehicleArchived(APIException):
    status_code = status.HTTP_409_CONFLICT
    default_code = "vehicle_archived"
    default_detail = "The vehicle is archived. Restore it before adding records."


def require_writer(garage_id: UUID, actor: User) -> None:
    if not GarageMembership.objects.filter(
        garage_id=garage_id, user=actor, role__in=(Role.OWNER, Role.MEMBER)
    ).exists():
        raise PermissionDenied("Viewers cannot change what this garage holds.")


@transaction.atomic
def create_reading(
    garage: Garage,
    *,
    actor: User,
    vehicle_id: UUID,
    client_id: UUID,
    occurred_at: datetime,
    entered_value: Decimal,
    entered_unit: str,
    meter_change: str = MeterChange.NONE.value,
    meter_end_value: Decimal | None = None,
    notes: str = "",
) -> tuple[Record, bool]:
    """Save an odometer reading. Returns it, and whether this call is the one that added it.

    One that contradicts its neighbours is saved too. Refusing it here would strand a record that
    a device confirmed offline. Vehicle distance flags it instead.
    """
    require_writer(garage.pk, actor)
    unit = ReadingUnit(entered_unit)
    details = {
        "entered_value": entered_value,
        "entered_unit": unit.value,
        "odometer_km": unit.to_km(entered_value),
        "meter_change": meter_change,
        "meter_end_value": meter_end_value,
    }
    common = {
        "vehicle_id": vehicle_id,
        "record_type": RecordType.READING.value,
        "occurred_at": occurred_at,
        "notes": notes,
    }

    def saved_before() -> Record | None:
        return _saved_before(garage, client_id, common, details)

    # Whoever archives the vehicle takes this lock too. A repeated request waits here until the
    # first one is done.
    vehicle = garage.vehicles.select_for_update(of=("self",)).filter(pk=vehicle_id).first()
    # Before the vehicle's own checks: a record that was accepted stays accepted, even if the
    # answer was lost and the vehicle has been archived since.
    if record := saved_before():
        return record, False
    if vehicle is None:
        raise NotFound
    if vehicle.is_archived:
        raise VehicleArchived
    try:
        with transaction.atomic():
            record = Record.objects.create(
                garage=garage, author=actor, client_id=client_id, **common
            )
            ReadingDetail.objects.create(record=record, **details)
    except IntegrityError:
        # The same client_id for another vehicle holds another lock, and was faster.
        if existing := saved_before():
            return existing, False
        raise
    return record, True


def summarize(garage: Garage, time_zone: str) -> dict[str, Any]:
    """How many records each vehicle has by month, so that a device can tell what it lacks."""
    try:
        zone = ZoneInfo(time_zone)
    except (KeyError, ValueError, OSError):  # Browsers may know zones this server does not.
        time_zone, zone = "UTC", ZoneInfo("UTC")
    as_of = timezone.now()
    found = garage.records.filter(deleted_at=None).values_list("vehicle_id", "occurred_at")
    months = Counter((vehicle, f"{at.astimezone(zone):%Y-%m}") for vehicle, at in found)
    return {
        "as_of": as_of,
        "time_zone": time_zone,
        "months": [
            {"vehicle_id": vehicle, "month": month, "records": count}
            for (vehicle, month), count in sorted(months.items())
        ],
    }


def _saved_before(
    garage: Garage,
    client_id: UUID,
    common: dict[str, Any],
    details: dict[str, Any] | None,
    expense: dict[str, str] | None = None,
) -> Record | None:
    """The record this client_id already made. Refuses one that says something else."""
    record = garage.records.select_related("reading", "expense").filter(client_id=client_id).first()
    if record is None:
        return None
    for saved, submitted in (
        (record, common),
        (getattr(record, "reading", None), details),
        (getattr(record, "expense", None), expense),
    ):
        if (saved is None) != (submitted is None):
            raise SubmissionConflict
        if submitted is None:
            continue
        if any(getattr(saved, name) != value for name, value in submitted.items()):
            raise SubmissionConflict
    return record
