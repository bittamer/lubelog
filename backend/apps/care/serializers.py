from decimal import Decimal
from typing import Any

from rest_framework import serializers

from apps.records.models import ReadingUnit
from apps.records.serializers import LARGEST_READING

from .models import Reminder


class DueOdometerSerializer(serializers.Serializer[Any]):
    """What the odometer should show when the work is due."""

    entered_value = serializers.DecimalField(
        max_digits=12, decimal_places=1, min_value=Decimal(0), max_value=LARGEST_READING
    )
    entered_unit = serializers.ChoiceField(choices=ReadingUnit.choices)


class SavedDueOdometerSerializer(serializers.Serializer[Any]):
    entered_value = serializers.DecimalField(
        max_digits=12, decimal_places=1, source="due_value", help_text="Exactly what was entered."
    )
    entered_unit = serializers.ChoiceField(choices=ReadingUnit.choices, source="due_unit")
    odometer_km = serializers.DecimalField(
        max_digits=12, decimal_places=1, source="due_km", help_text="The same in kilometres."
    )
    set_at = serializers.DateTimeField(
        source="due_set_at",
        help_text="When it was chosen. It means the odometer the vehicle had then.",
    )


class ReminderSerializer(serializers.ModelSerializer[Reminder]):
    garage_id = serializers.UUIDField(read_only=True)
    vehicle_id = serializers.UUIDField(read_only=True)
    client_id = serializers.UUIDField(read_only=True)
    due_odometer = SavedDueOdometerSerializer(read_only=True, allow_null=True)
    snoozed_until = serializers.DateField(
        read_only=True,
        allow_null=True,
        help_text="Alerts stay quiet before this day. What makes the work due is unchanged.",
    )
    completed_at = serializers.DateTimeField(
        read_only=True, allow_null=True, help_text="Null while there is something to do."
    )

    class Meta:
        model = Reminder
        fields = (
            "id",
            "garage_id",
            "vehicle_id",
            "client_id",
            "title",
            "notes",
            "due_date",
            "due_odometer",
            "snoozed_until",
            "completed_at",
            "version",
            "created_at",
            "updated_at",
        )
        read_only_fields = fields


class ReminderListSerializer(serializers.Serializer[Any]):
    reminders = ReminderSerializer(many=True, help_text="Oldest first.")


class ReminderDetailsSerializer(serializers.Serializer[Any]):
    """Everything an owner writes. What is left out is cleared."""

    title = serializers.CharField(max_length=200)
    notes = serializers.CharField(max_length=5000, allow_blank=True, default="")
    due_date = serializers.DateField(allow_null=True, default=None)
    due_odometer = DueOdometerSerializer(allow_null=True, default=None)


class NewReminderSerializer(ReminderDetailsSerializer):
    client_id = serializers.UUIDField(
        help_text="A new random UUID for each reminder. Sending it again after a lost answer "
        "returns the reminder it already made."
    )
    vehicle_id = serializers.UUIDField()


class SnoozeSerializer(serializers.Serializer[Any]):
    until = serializers.DateField(
        allow_null=True, help_text="The first day with alerts again. Null ends the pause."
    )
