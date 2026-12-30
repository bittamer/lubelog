from datetime import datetime
from decimal import ROUND_HALF_UP, Decimal
from typing import Any
from uuid import UUID

from django.db import IntegrityError, transaction
from rest_framework import serializers
from rest_framework.exceptions import NotFound, ValidationError

from apps.accounts.models import User
from apps.garages.models import Garage
from apps.vehicles.models import Powertrain

from .models import ChargingCurrent, ChargingDetail, ReadingDetail, ReadingUnit, Record, RecordType
from .services import SubmissionConflict, VehicleArchived, require_writer


class ChargingSerializer(serializers.ModelSerializer[ChargingDetail]):
    current = serializers.ChoiceField(
        choices=ChargingCurrent.choices, required=False, allow_null=True
    )
    energy_kwh = serializers.DecimalField(
        max_digits=9, decimal_places=3, min_value=Decimal("0.001"), required=False, allow_null=True
    )
    power_kw = serializers.DecimalField(
        max_digits=9, decimal_places=3, min_value=Decimal("0.001"), required=False, allow_null=True
    )
    tariff_per_kwh = serializers.DecimalField(
        max_digits=14, decimal_places=6, min_value=Decimal(0), required=False, allow_null=True
    )
    battery_start = serializers.IntegerField(
        min_value=0, max_value=100, required=False, allow_null=True
    )
    battery_end = serializers.IntegerField(
        min_value=0, max_value=100, required=False, allow_null=True
    )
    duration_minutes = serializers.IntegerField(
        min_value=1, max_value=2147483647, required=False, allow_null=True
    )

    class Meta:
        model = ChargingDetail
        fields = (
            "current",
            "energy_kwh",
            "power_kw",
            "tariff_per_kwh",
            "battery_start",
            "battery_end",
            "duration_minutes",
            "location",
        )


class SessionReadingSerializer(serializers.Serializer[Any]):
    entered_value = serializers.DecimalField(max_digits=8, decimal_places=1, min_value=Decimal(0))
    entered_unit = serializers.ChoiceField(choices=ReadingUnit.choices)


class NewChargingSerializer(serializers.Serializer[Any]):
    client_id = serializers.UUIDField()
    vehicle_id = serializers.UUIDField()
    occurred_at = serializers.DateTimeField()
    notes = serializers.CharField(max_length=5000, required=False, allow_blank=True)
    charging = ChargingSerializer()
    reading = SessionReadingSerializer(required=False, allow_null=True)
    total_amount = serializers.DecimalField(
        max_digits=17, decimal_places=3, min_value=Decimal(0), required=False, allow_null=True
    )
    currency = serializers.CharField(max_length=3, required=False, allow_blank=True)

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        detail = attrs["charging"]
        energy, tariff = detail.get("energy_kwh"), detail.get("tariff_per_kwh")
        total = attrs.get("total_amount")
        if energy is None and total is None:
            raise ValidationError({"charging": "Enter energy or a known total, including zero."})
        if total is None and tariff is not None:
            total = (energy * tariff).quantize(Decimal("0.001"), rounding=ROUND_HALF_UP)
            attrs["total_amount"] = total
        if (total is not None) != bool(attrs.get("currency")):
            raise ValidationError({"currency": "Supply the garage currency with a known cost."})
        return attrs


@transaction.atomic
def create_charging(
    garage: Garage,
    *,
    actor: User,
    vehicle_id: UUID,
    client_id: UUID,
    occurred_at: datetime,
    charging: dict[str, Any],
    reading: dict[str, Any] | None = None,
    notes: str = "",
    total_amount: Decimal | None = None,
    currency: str = "",
) -> tuple[Record, bool]:
    garage = Garage.objects.select_for_update(no_key=True).get(pk=garage.pk)
    require_writer(garage.pk, actor)
    vehicle = garage.vehicles.select_for_update().filter(pk=vehicle_id).first()
    common: dict[str, Any] = dict(
        vehicle_id=vehicle_id,
        occurred_at=occurred_at,
        notes=notes,
        total_amount=total_amount,
        currency=currency,
        record_type=RecordType.CHARGING,
    )
    existing = (
        garage.records.select_related("reading", "charging").filter(client_id=client_id).first()
    )
    if existing:
        if existing.deleted_at is not None:
            raise SubmissionConflict
        if any(getattr(existing, k) != v for k, v in common.items()):
            raise SubmissionConflict
        if any(
            getattr(existing.charging, k) != charging.get(k) for k in ChargingSerializer.Meta.fields
        ):
            raise SubmissionConflict
        previous = getattr(existing, "reading", None)
        if bool(previous) != bool(reading) or (
            reading and any(getattr(previous, k) != v for k, v in reading.items())
        ):
            raise SubmissionConflict
        return existing, False
    if vehicle is None:
        raise NotFound
    if vehicle.is_archived:
        raise VehicleArchived
    if vehicle.powertrain not in (Powertrain.PLUG_IN_HYBRID, Powertrain.BATTERY_ELECTRIC):
        raise ValidationError({"vehicle_id": "Choose a plug-in vehicle."})
    if total_amount is not None:
        if currency != garage.currency:
            raise ValidationError({"currency": "The garage currency has changed."})
        if not garage.currency_locked:
            garage.currency_locked = True
            garage.save(update_fields=["currency_locked"])
    # A standalone reading for a different vehicle can race this client_id without
    # taking the currency lock. Only one of them can claim it.
    try:
        with transaction.atomic():
            record = Record.objects.create(
                garage=garage, author=actor, client_id=client_id, **common
            )
    except IntegrityError:
        if garage.records.filter(client_id=client_id).exists():
            raise SubmissionConflict from None
        raise
    ChargingDetail.objects.create(record=record, **charging)
    if reading:
        km = ReadingUnit(reading["entered_unit"]).to_km(reading["entered_value"])
        ReadingDetail.objects.create(record=record, odometer_km=km, **reading)
    return record, True
