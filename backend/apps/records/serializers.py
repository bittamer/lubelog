from decimal import Decimal
from typing import Any

from drf_spectacular.utils import extend_schema_field, extend_schema_serializer
from rest_framework import serializers

from apps.care.completion import CompletedSerializer, completed_by

from .charging import ChargingSerializer
from .distance import DistanceProblem
from .expenses import ExpenseSerializer
from .fuel import Exact, FuelSerializer, complete_purchase
from .maintenance import MaintenanceSerializer, VisitReadingSerializer
from .models import MeterChange, ReadingDetail, ReadingUnit, Record, tenths

# Seven digits hold any real odometer, and their conversion always fits the columns.
LARGEST_READING = Decimal("9999999.9")
# Where an odometer with seven digits starts again.
LARGEST_ROLLOVER = Decimal(10_000_000)
METER_CHANGE = "Whether the odometer was replaced or rolled over since the reading before."
METER_END = (
    "In entered_unit. After a replacement the old odometer's last reading, or null when nobody "
    "noted it. After a rollover the number at which it starts again, such as 100000."
)


class ReadingSerializer(serializers.ModelSerializer[ReadingDetail]):
    entered_value = serializers.DecimalField(
        max_digits=12, decimal_places=1, read_only=True, help_text="Exactly what was entered."
    )
    odometer_km = serializers.DecimalField(
        max_digits=12, decimal_places=1, read_only=True, help_text="The same in kilometres."
    )
    meter_change = serializers.ChoiceField(
        choices=MeterChange.choices, read_only=True, help_text=METER_CHANGE
    )
    meter_end_value = serializers.DecimalField(
        max_digits=12, decimal_places=1, read_only=True, allow_null=True, help_text=METER_END
    )

    class Meta:
        model = ReadingDetail
        fields = (
            "entered_value",
            "entered_unit",
            "odometer_km",
            "meter_change",
            "meter_end_value",
        )
        read_only_fields = fields


class NoteSerializer(serializers.Serializer[Any]):
    tags = serializers.ListField(child=serializers.CharField(max_length=100), default=list)
    related_id = serializers.UUIDField(allow_null=True, default=None)


class NewNoteSerializer(serializers.Serializer[Any]):
    client_id = serializers.UUIDField()
    vehicle_id = serializers.UUIDField()
    occurred_at = serializers.DateTimeField()
    notes = serializers.CharField(max_length=5000)
    note = NoteSerializer(required=False)
    reading = VisitReadingSerializer(required=False, allow_null=True)


# Record is a type in Dart itself, so the client needs another name.
@extend_schema_serializer(component_name="TimelineRecord")
class RecordSerializer(serializers.ModelSerializer[Record]):
    garage_id = serializers.UUIDField(read_only=True)
    vehicle_id = serializers.UUIDField(read_only=True)
    author_id = serializers.UUIDField(
        read_only=True,
        allow_null=True,
        help_text="Null for an imported record if nobody knows who wrote it.",
    )
    client_id = serializers.UUIDField(
        read_only=True, help_text="Chosen by the device that saved the record first."
    )
    currency = serializers.CharField(
        read_only=True, help_text="Empty without any amount, including work items."
    )
    maintenance = MaintenanceSerializer(read_only=True, allow_null=True)
    fuel = FuelSerializer(read_only=True, allow_null=True)
    charging = ChargingSerializer(read_only=True, allow_null=True)
    note = NoteSerializer(read_only=True, allow_null=True)
    expense = ExpenseSerializer(read_only=True, allow_null=True)
    reading = ReadingSerializer(
        read_only=True,
        allow_null=True,
        help_text="Present for any record with an odometer reading.",
    )
    completes = serializers.SerializerMethodField(
        help_text="The reminders this visit or payment names, and what came of each."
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
            "maintenance",
            "fuel",
            "charging",
            "expense",
            "note",
            "completes",
        )
        read_only_fields = fields

    @extend_schema_field(CompletedSerializer(allow_null=True))
    def get_completes(self, record: Record) -> dict[str, Any] | None:
        completed = completed_by(record)
        return None if completed is None else dict(CompletedSerializer(completed).data)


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
    meter_change = serializers.ChoiceField(
        choices=MeterChange.choices, required=False, help_text=METER_CHANGE
    )
    meter_end_value = serializers.DecimalField(
        max_digits=12,
        decimal_places=1,
        min_value=Decimal(0),
        max_value=LARGEST_ROLLOVER,
        required=False,
        allow_null=True,
        help_text=METER_END,
    )
    notes = serializers.CharField(max_length=5000, required=False, allow_blank=True)

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        """Only what is impossible by itself. A reading that contradicts others is still kept."""
        change, end = attrs.get("meter_change", MeterChange.NONE), attrs.get("meter_end_value")
        problem = None
        if change == MeterChange.NONE and end is not None:
            problem = "Only a replacement or a rollover has this."
        elif change == MeterChange.ROLLOVER and end is None:
            problem = "Say where the odometer rolls over."
        elif change == MeterChange.ROLLOVER and end <= attrs["entered_value"]:
            problem = "An odometer rolls over above what it shows afterwards."
        if problem:
            raise serializers.ValidationError({"meter_end_value": [problem]})
        return attrs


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


class ToATenth(serializers.DecimalField):
    """Exact until here."""

    def __init__(self, **options: Any) -> None:
        super().__init__(max_digits=12, decimal_places=1, read_only=True, **options)

    def to_representation(self, value: Decimal) -> str:
        return str(tenths(value))


class MeasuredReadingSerializer(serializers.Serializer[Any]):
    client_id = serializers.UUIDField(source="reading.id", help_text="Names the record.")
    trip_km = ToATenth(
        allow_null=True,
        help_text="Since the last counted reading. Null for the first one and where nobody knows.",
    )
    distance_km = ToATenth(
        allow_null=True, help_text="The vehicle's total by then. Null when it is not counted."
    )
    problem = serializers.ChoiceField(
        choices=DistanceProblem.choices,
        help_text="out_of_line contradicts the readings around it and is not counted. After "
        "unexplained_drop and end_unknown the distance since the reading before is unknown.",
    )


class VehicleDistanceSerializer(serializers.Serializer[Any]):
    distance_km = ToATenth(
        allow_null=True,
        help_text="What the vehicle covered across replacements and rollovers. Null without a "
        "reading.",
    )
    complete = serializers.BooleanField(
        help_text="False while a reading has a problem. The distance is then a minimum."
    )
    readings = MeasuredReadingSerializer(many=True, help_text="Oldest first.")


class LinkedReadingSerializer(serializers.Serializer[Any]):
    entered_value = serializers.DecimalField(
        max_digits=12, decimal_places=1, min_value=Decimal(0), max_value=LARGEST_READING
    )
    entered_unit = serializers.ChoiceField(choices=ReadingUnit.choices)


class NewFuelSerializer(serializers.Serializer[Any]):
    client_id = serializers.UUIDField()
    vehicle_id = serializers.UUIDField()
    occurred_at = serializers.DateTimeField()
    notes = serializers.CharField(max_length=5000, required=False, allow_blank=True)
    total_amount = Exact(
        max_digits=17, decimal_places=3, min_value=Decimal(0), allow_null=True, default=None
    )
    currency = serializers.CharField(max_length=3, allow_blank=True, default="")
    fuel = FuelSerializer()
    reading = LinkedReadingSerializer(required=False, allow_null=True)

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        complete_purchase(attrs)
        return attrs
