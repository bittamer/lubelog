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
from rest_framework.exceptions import APIException, NotFound, PermissionDenied, ValidationError

from apps.accounts.models import User
from apps.garages.models import Garage, GarageMembership, Role
from apps.vehicles.models import Powertrain

from .models import (
    FuelDetail,
    MeterChange,
    NoteDetail,
    ReadingDetail,
    ReadingUnit,
    Record,
    RecordType,
)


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

    return _create(garage, actor, client_id, common, details, None)


@transaction.atomic
def create_fuel(
    garage: Garage,
    *,
    actor: User,
    vehicle_id: UUID,
    client_id: UUID,
    occurred_at: datetime,
    fuel: dict[str, Any],
    total_amount: Decimal | None,
    currency: str,
    reading: dict[str, Any] | None = None,
    notes: str = "",
) -> tuple[Record, bool]:
    require_writer(garage.pk, actor)
    common = {
        "vehicle_id": vehicle_id,
        "record_type": RecordType.FUEL.value,
        "occurred_at": occurred_at,
        "notes": notes,
        "total_amount": total_amount,
        "currency": currency,
    }
    if reading:
        reading = {
            **reading,
            "odometer_km": ReadingUnit(reading["entered_unit"]).to_km(reading["entered_value"]),
        }
    if total_amount is not None:
        garage = Garage.objects.select_for_update(no_key=True).get(pk=garage.pk)
    return _create(garage, actor, client_id, common, reading, fuel)


@transaction.atomic
def create_note(
    garage: Garage,
    *,
    actor: User,
    vehicle_id: UUID,
    client_id: UUID,
    occurred_at: datetime,
    notes: str,
    note: dict[str, Any] | None = None,
    reading: dict[str, Any] | None = None,
) -> tuple[Record, bool]:
    require_writer(garage.pk, actor)
    common = dict(
        vehicle_id=vehicle_id,
        record_type=RecordType.NOTE.value,
        occurred_at=occurred_at,
        notes=notes,
    )
    if reading:
        reading = {
            **reading,
            "odometer_km": ReadingUnit(reading["entered_unit"]).to_km(reading["entered_value"]),
        }
    detail = {"tags": [], "related_id": None, **(note or {})}
    return _create(garage, actor, client_id, common, reading, None, note=detail)


def _create(
    garage: Garage,
    actor: User,
    client_id: UUID,
    common: dict[str, Any],
    details: dict[str, Any] | None,
    fuel: dict[str, Any] | None,
    note: dict[str, Any] | None = None,
) -> tuple[Record, bool]:
    vehicle_id = common["vehicle_id"]

    def saved_before() -> Record | None:
        return _saved_before(garage, client_id, common, details, fuel=fuel, note=note)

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
    if (
        note
        and note["related_id"] is not None
        and (
            not garage.records.select_for_update()
            .filter(pk=note["related_id"], vehicle_id=vehicle_id, deleted_at=None)
            .exists()
        )
    ):
        raise ValidationError({"related_id": ["Choose a record on this vehicle."]})
    if fuel is not None and vehicle.powertrain == Powertrain.BATTERY_ELECTRIC:
        raise ValidationError({"vehicle_id": ["This vehicle does not take fuel."]})
    if common.get("total_amount") is not None:
        if garage.currency != common["currency"]:
            raise ValidationError({"currency": ["Use the garage currency."]})
        if not garage.currency_locked:
            garage.currency_locked = True
            garage.save(update_fields=["currency_locked"])
    try:
        with transaction.atomic():
            record = Record.objects.create(
                garage=garage, author=actor, client_id=client_id, **common
            )
            if note is not None:
                NoteDetail.objects.create(record=record, **note)
            if details is not None:
                ReadingDetail.objects.create(record=record, **details)
            if fuel is not None:
                FuelDetail.objects.create(record=record, **fuel)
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
    fuel: dict[str, Any] | None = None,
    note: dict[str, Any] | None = None,
) -> Record | None:
    """The record this client_id already made. Refuses one that says something else."""
    record = (
        garage.records.select_related("reading", "fuel", "expense", "note")
        .filter(client_id=client_id)
        .first()
    )
    if record is None:
        return None
    if record.deleted_at is not None:
        raise SubmissionConflict
    for saved, submitted in (
        (record, common),
        (getattr(record, "reading", None), details),
        (getattr(record, "fuel", None), fuel),
        (getattr(record, "expense", None), expense),
        (getattr(record, "note", None), note),
    ):
        if (saved is None) != (submitted is None):
            raise SubmissionConflict
        if submitted is None:
            continue
        if any(getattr(saved, name) != value for name, value in submitted.items()):
            raise SubmissionConflict
    return record
