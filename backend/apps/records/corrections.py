"""Versioned replacement and removal of one timeline entry."""

from typing import Any
from uuid import UUID

from django.db import transaction
from django.utils import timezone
from rest_framework import serializers
from rest_framework.exceptions import APIException, NotFound, ValidationError

from apps.accounts.models import User
from apps.attachments.services import remove_attachments_of
from apps.care import completion
from apps.garages.models import Garage

from .charging import NewChargingSerializer
from .expenses import CurrencyMismatch, NewExpenseSerializer
from .maintenance import NewMaintenanceSerializer
from .models import (
    ChargingDetail,
    ExpenseDetail,
    FuelDetail,
    MaintenanceDetail,
    NoteDetail,
    ReadingDetail,
    ReadingUnit,
    Record,
    RecordType,
    WorkItem,
)
from .serializers import NewFuelSerializer, NewNoteSerializer, NewReadingSerializer
from .services import VehicleArchived, require_writer


class ExpectedVersionSerializer(serializers.Serializer[Any]):
    version = serializers.IntegerField(min_value=1)


class CorrectionSerializer(serializers.Serializer[Any]):
    """Exactly one complete submission matching the original record type."""

    reading = NewReadingSerializer(required=False)
    note = NewNoteSerializer(required=False)
    fuel = NewFuelSerializer(required=False)
    maintenance = NewMaintenanceSerializer(required=False)
    charging = NewChargingSerializer(required=False)
    expense = NewExpenseSerializer(required=False)


class StaleRecord(APIException):
    status_code = 409
    default_code = "stale_record"
    default_detail = "The record changed. Review the latest version before saving."


@transaction.atomic
def change_record(
    garage: Garage,
    actor: User,
    record_id: UUID,
    version: int,
    correction: dict[str, Any] | None,
) -> Record:
    # Same lock order as capture. The vehicle lock also excludes uploads and archival.
    garage = Garage.objects.select_for_update(no_key=True).get(pk=garage.pk)
    require_writer(garage.pk, actor)
    vehicle = garage.vehicles.select_for_update(of=("self",)).filter(records__id=record_id).first()
    if vehicle is None:
        raise NotFound
    record = garage.records.select_for_update().filter(pk=record_id).first()
    if record is None:
        raise NotFound
    if record.deleted_at is not None:
        # A lost DELETE reply can be retried by a current writer. Never change the
        # tombstone or acknowledge a removal of a different version.
        if correction is None and record.version == version + 1:
            return record
        raise NotFound
    if record.version != version:
        raise StaleRecord
    if vehicle.is_archived:
        raise VehicleArchived
    before = completion.standing(record)
    if correction is None:
        remove_attachments_of(record)
        record.deleted_at = timezone.now()
    else:
        if set(correction) != {record.record_type}:
            raise ValidationError("Supply only the original record type.")
        data = correction[record.record_type]
        if data["client_id"] != record.client_id or data["vehicle_id"] != record.vehicle_id:
            raise ValidationError("The record and vehicle must stay the same.")
        record.occurred_at = data["occurred_at"]
        record.notes = data.get("notes", "")
        record.description = data.get("description", "")
        record.total_amount = data.get("total_amount")
        record.currency = data.get("currency", "")
        if record.currency:
            if record.currency != garage.currency:
                raise CurrencyMismatch
            if not garage.currency_locked:
                garage.currency_locked = True
                garage.save(update_fields=["currency_locked"])
        _replace_details(record, data)
    record.version += 1
    record.save()
    if correction is None:
        completion.take_back(before)
    elif record.record_type in (RecordType.MAINTENANCE, RecordType.EXPENSE):
        completion.correct(record, before, data)
    return record


def _replace_details(record: Record, data: dict[str, Any]) -> None:
    reading = data.get("reading")
    if record.record_type == RecordType.READING:
        reading = {
            k: data[k]
            for k in ("entered_value", "entered_unit", "meter_change", "meter_end_value")
            if k in data
        }
    elif record.record_type == RecordType.MAINTENANCE:
        visit = data["maintenance"].copy()
        items = visit.pop("items")
        detail = MaintenanceDetail(record=record, **visit)
        detail.save(force_update=True)
        detail.items.all().delete()
        WorkItem.objects.bulk_create(
            [WorkItem(visit=detail, position=i, **item) for i, item in enumerate(items)]
        )
    elif record.record_type == RecordType.NOTE:
        detail_note = data.get("note", {})
        target = detail_note.get("related_id")
        if target is not None and (
            target == record.pk
            or (
                target != record.note.related_id
                and not Record.objects.select_for_update()
                .filter(
                    pk=target,
                    garage_id=record.garage_id,
                    vehicle_id=record.vehicle_id,
                    deleted_at=None,
                )
                .exists()
            )
        ):
            raise ValidationError({"related_id": ["Choose another record on this vehicle."]})
        NoteDetail(record=record, **detail_note).save(force_update=True)
    elif record.record_type == RecordType.FUEL:
        FuelDetail(record=record, **data["fuel"]).save(force_update=True)
    elif record.record_type == RecordType.CHARGING:
        ChargingDetail(record=record, **data["charging"]).save(force_update=True)
    elif record.record_type == RecordType.EXPENSE:
        ExpenseDetail(record=record, **data["expense"]).save(force_update=True)
    if reading:
        km = ReadingUnit(reading["entered_unit"]).to_km(reading["entered_value"])
        ReadingDetail(record=record, odometer_km=km, **reading).save()
    else:
        ReadingDetail.objects.filter(record=record).delete()
