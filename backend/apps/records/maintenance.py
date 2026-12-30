"""A workshop visit, its optional reading and the work on its bill."""

from decimal import Decimal
from typing import Any
from uuid import UUID

from django.db import IntegrityError, transaction
from rest_framework import serializers
from rest_framework.exceptions import NotFound

from apps.accounts.models import User
from apps.care.completion import (
    COMPLETES_HELP,
    CompletesSerializer,
    check_day,
    complete,
    says_the_same,
)
from apps.garages.models import Garage

from .models import (
    MaintenanceDetail,
    ReadingDetail,
    ReadingUnit,
    Record,
    RecordType,
    VisitCategory,
    WorkItem,
)
from .services import SubmissionConflict, VehicleArchived, require_writer


class ExactDecimal(serializers.DecimalField):
    def to_internal_value(self, data: Any) -> Decimal:
        if not isinstance(data, str):
            raise serializers.ValidationError("Use a decimal string.")
        return super().to_internal_value(data)


class Amount(ExactDecimal):
    def __init__(self) -> None:
        super().__init__(
            max_digits=17, decimal_places=3, min_value=Decimal(0), allow_null=True, default=None
        )


class WorkItemSerializer(serializers.Serializer[Any]):
    description = serializers.CharField(max_length=200)
    amount = Amount()


class MaintenanceSerializer(serializers.Serializer[Any]):
    category = serializers.ChoiceField(choices=VisitCategory.choices)
    workshop = serializers.CharField(max_length=200, allow_blank=True, default="")
    tags = serializers.ListField(child=serializers.CharField(max_length=100), default=list)
    items = WorkItemSerializer(many=True, default=list)


class VisitReadingSerializer(serializers.Serializer[Any]):
    entered_value = ExactDecimal(
        max_digits=12, decimal_places=1, min_value=Decimal(0), max_value=Decimal("9999999.9")
    )
    entered_unit = serializers.ChoiceField(choices=ReadingUnit.choices)


class NewMaintenanceSerializer(serializers.Serializer[Any]):
    client_id = serializers.UUIDField()
    vehicle_id = serializers.UUIDField()
    occurred_at = serializers.DateTimeField()
    description = serializers.CharField(max_length=200)
    notes = serializers.CharField(max_length=5000, allow_blank=True, default="")
    total_amount = Amount()
    currency = serializers.CharField(
        max_length=3,
        allow_blank=True,
        default="",
        help_text="Garage currency when any amount is known, even zero.",
    )
    reading = VisitReadingSerializer(required=False, allow_null=True)
    maintenance = MaintenanceSerializer()
    completes = CompletesSerializer(required=False, allow_null=True, help_text=COMPLETES_HELP)

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        check_day(attrs)
        has_money = attrs["total_amount"] is not None or any(
            item["amount"] is not None for item in attrs["maintenance"]["items"]
        )
        if bool(attrs["currency"]) != has_money:
            raise serializers.ValidationError(
                {"currency": "Supply the currency only with an amount."}
            )
        return attrs


@transaction.atomic
def create_maintenance(
    garage: Garage,
    *,
    actor: User,
    client_id: UUID,
    maintenance: dict[str, Any],
    reading: dict[str, Any] | None = None,
    completes: dict[str, Any] | None = None,
    **common: Any,
) -> tuple[Record, bool]:
    require_writer(garage.pk, actor)
    # Serialize first amounts with garage currency changes and retries on any vehicle.
    current = Garage.objects.select_for_update(no_key=True).get(pk=garage.pk)
    vehicle = (
        current.vehicles.select_for_update(of=("self",)).filter(pk=common["vehicle_id"]).first()
    )
    saved = (
        current.records.select_related("maintenance", "reading").filter(client_id=client_id).first()
    )
    if saved:
        if saved.deleted_at is not None:
            raise SubmissionConflict
        if (
            saved.record_type != RecordType.MAINTENANCE
            or any(getattr(saved, key) != value for key, value in common.items())
            or MaintenanceSerializer(saved.maintenance).data
            != MaintenanceSerializer(maintenance).data
            or (VisitReadingSerializer(saved.reading).data if hasattr(saved, "reading") else None)
            != (VisitReadingSerializer(reading).data if reading else None)
            or not says_the_same(saved, completes)
        ):
            raise SubmissionConflict
        return saved, False
    if not vehicle:
        raise NotFound
    if vehicle.is_archived:
        raise VehicleArchived
    if common["currency"]:
        if common["currency"] != current.currency:
            raise serializers.ValidationError({"currency": "The garage currency changed."})
        if not current.currency_locked:
            current.currency_locked = True
            current.save(update_fields=["currency_locked"])
    try:
        with transaction.atomic():
            record = Record.objects.create(
                garage=current,
                author=actor,
                client_id=client_id,
                record_type=RecordType.MAINTENANCE,
                **common,
            )
    except IntegrityError as error:
        # A different kind of record on another vehicle may have claimed this ID.
        if current.records.filter(client_id=client_id).exists():
            raise SubmissionConflict from error
        raise
    maintenance = maintenance.copy()
    items = maintenance.pop("items")
    detail = MaintenanceDetail.objects.create(record=record, **maintenance)
    WorkItem.objects.bulk_create(
        [WorkItem(visit=detail, position=i, **item) for i, item in enumerate(items)]
    )
    if reading:
        km = ReadingUnit(reading["entered_unit"]).to_km(reading["entered_value"])
        ReadingDetail.objects.create(record=record, odometer_km=km, **reading)
    complete(record, completes)
    return record, True
