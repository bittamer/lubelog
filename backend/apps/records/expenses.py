"""Confirmed standalone payments, with an optional observation on the same record."""

import re
from datetime import datetime
from decimal import Decimal
from typing import Any
from uuid import UUID

from django.db import IntegrityError, transaction
from rest_framework import serializers, status
from rest_framework.exceptions import APIException, NotFound

from apps.accounts.models import User
from apps.garages.models import Garage

from .models import ExpenseCategory, ExpenseDetail, ReadingDetail, ReadingUnit, Record, RecordType
from .services import VehicleArchived, _saved_before, require_writer


class ExpenseSerializer(serializers.Serializer[Any]):
    category = serializers.ChoiceField(choices=ExpenseCategory.choices)
    label = serializers.CharField(  # type: ignore[assignment]
        max_length=80, allow_blank=True, default=""
    )


class ExactDecimal(serializers.DecimalField):
    def to_internal_value(self, data: Any) -> Decimal:
        if not isinstance(data, str) or not re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", data):
            raise serializers.ValidationError("Send a nonnegative decimal string.")
        return super().to_internal_value(data)


class ExpenseReadingSerializer(serializers.Serializer[Any]):
    entered_value = ExactDecimal(max_digits=8, decimal_places=1, min_value=Decimal(0))
    entered_unit = serializers.ChoiceField(choices=ReadingUnit.choices)


class NewExpenseSerializer(serializers.Serializer[Any]):
    client_id = serializers.UUIDField()
    vehicle_id = serializers.UUIDField()
    occurred_at = serializers.DateTimeField()
    total_amount = ExactDecimal(max_digits=17, decimal_places=3, min_value=Decimal(0))
    currency = serializers.RegexField(r"^[A-Z]{3}$")
    expense = ExpenseSerializer()
    reading = ExpenseReadingSerializer(required=False, allow_null=True)
    notes = serializers.CharField(max_length=5000, required=False, allow_blank=True)

    def to_internal_value(self, data: Any) -> Any:
        # ApiError maps each field name to a list, including errors inside typed details.
        try:
            return super().to_internal_value(data)
        except serializers.ValidationError as error:
            if not isinstance(error.detail, dict):
                raise
            fields = {}
            for name, messages in error.detail.items():
                if isinstance(messages, dict):
                    fields.update({f"{name}.{key}": value for key, value in messages.items()})
                else:
                    fields[str(name)] = messages
            raise serializers.ValidationError(fields) from error


class CurrencyMismatch(APIException):
    status_code = status.HTTP_409_CONFLICT
    default_code = "currency_mismatch"
    default_detail = "This payment uses another currency than the garage."


@transaction.atomic
def create_expense(
    garage: Garage,
    *,
    actor: User,
    vehicle_id: UUID,
    client_id: UUID,
    occurred_at: datetime,
    total_amount: Decimal,
    currency: str,
    expense: dict[str, str],
    reading: dict[str, Any] | None = None,
    notes: str = "",
) -> tuple[Record, bool]:
    require_writer(garage.pk, actor)
    garage = Garage.objects.select_for_update(no_key=True).get(pk=garage.pk)
    vehicle = garage.vehicles.select_for_update(of=("self",)).filter(pk=vehicle_id).first()
    common = dict(
        vehicle_id=vehicle_id,
        record_type=RecordType.EXPENSE.value,
        occurred_at=occurred_at,
        total_amount=total_amount,
        currency=currency,
        notes=notes,
    )
    if reading:
        unit = ReadingUnit(reading["entered_unit"])
        reading = {**reading, "odometer_km": unit.to_km(reading["entered_value"])}
    if saved := _saved_before(garage, client_id, common, reading, expense):
        return saved, False
    if vehicle is None:
        raise NotFound
    if vehicle.is_archived:
        raise VehicleArchived
    if garage.currency != currency:
        raise CurrencyMismatch
    if not garage.currency_locked:
        garage.currency_locked = True
        garage.save(update_fields=["currency_locked"])
    try:
        with transaction.atomic():
            record = Record.objects.create(
                garage=garage, author=actor, client_id=client_id, **common
            )
    except IntegrityError:
        # A nonmonetary record on another vehicle can race us for this client_id.
        if saved := _saved_before(garage, client_id, common, reading, expense):
            return saved, False
        raise
    ExpenseDetail.objects.create(record=record, **expense)
    if reading:
        ReadingDetail.objects.create(record=record, **reading)
    return record, True
