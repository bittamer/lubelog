from decimal import Decimal
from typing import Any

from drf_spectacular.utils import extend_schema_serializer
from rest_framework import serializers

from .models import ReadingDetail, ReadingUnit, Record

# Seven digits hold any real odometer, and their conversion always fits the columns.
LARGEST_READING = Decimal("9999999.9")


class ReadingSerializer(serializers.ModelSerializer[ReadingDetail]):
    entered_value = serializers.DecimalField(
        max_digits=12, decimal_places=1, read_only=True, help_text="Exactly what was entered."
    )
    odometer_km = serializers.DecimalField(
        max_digits=12, decimal_places=1, read_only=True, help_text="The same in kilometres."
    )

    class Meta:
        model = ReadingDetail
        fields = ("entered_value", "entered_unit", "odometer_km")
        read_only_fields = fields


# Record is a type in Dart itself, so the client needs another name.
@extend_schema_serializer(component_name="TimelineRecord")
class RecordSerializer(serializers.ModelSerializer[Record]):
    garage_id = serializers.UUIDField(read_only=True)
    vehicle_id = serializers.UUIDField(read_only=True)
    author_id = serializers.UUIDField(read_only=True)
    client_id = serializers.UUIDField(
        read_only=True, help_text="Chosen by the device that saved the record first."
    )
    currency = serializers.CharField(read_only=True, help_text="Empty without an amount.")
    reading = ReadingSerializer(
        read_only=True, allow_null=True, help_text="Present when record_type is reading."
    )

    class Meta:
        model = Record
        fields = (
            "id",
            "garage_id",
            "vehicle_id",
            "client_id",
            "record_type",
            "occurred_at",
            "description",
            "notes",
            "total_amount",
            "currency",
            "author_id",
            "version",
            "created_at",
            "updated_at",
            "reading",
        )
        read_only_fields = fields


@extend_schema_serializer(component_name="Timeline")
class RecordListSerializer(serializers.Serializer[Any]):
    records = RecordSerializer(many=True, help_text="Newest first.")


class NewReadingSerializer(serializers.Serializer[Any]):
    client_id = serializers.UUIDField(
        help_text="A new random UUID for each reading. Sending it again after a lost answer "
        "returns the record it already made."
    )
    vehicle_id = serializers.UUIDField()
    occurred_at = serializers.DateTimeField(help_text="When the odometer showed this.")
    entered_value = serializers.DecimalField(
        max_digits=12, decimal_places=1, min_value=Decimal(0), max_value=LARGEST_READING
    )
    entered_unit = serializers.ChoiceField(choices=ReadingUnit.choices)
    notes = serializers.CharField(max_length=5000, required=False, allow_blank=True)


class RecordFilterSerializer(serializers.Serializer[Any]):
    vehicle_id = serializers.UUIDField(required=False, help_text="Only this vehicle's records.")
    active_only = serializers.BooleanField(
        default=False, help_text="Leave out the records of archived vehicles."
    )


class SummaryFilterSerializer(serializers.Serializer[Any]):
    time_zone = serializers.CharField(
        default="UTC",
        max_length=64,
        help_text="Where months begin, such as Asia/Jakarta. An unknown name counts as UTC.",
    )


class MonthSummarySerializer(serializers.Serializer[Any]):
    vehicle_id = serializers.UUIDField()
    month = serializers.RegexField(r"^\d{4}-\d{2}$", help_text="Such as 2026-12.")
    records = serializers.IntegerField(min_value=1)


class HistorySummarySerializer(serializers.Serializer[Any]):
    as_of = serializers.DateTimeField(help_text="When this was counted.")
    time_zone = serializers.CharField(help_text="The one the months follow.")
    months = MonthSummarySerializer(
        many=True, help_text="Every month with records, by vehicle. Archived vehicles included."
    )
