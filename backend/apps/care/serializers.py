from datetime import timedelta
from decimal import Decimal
from typing import Any

from django.utils import timezone
from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.records.expenses import ExactDecimal
from apps.records.models import ExpenseCategory, ReadingUnit
from apps.records.serializers import LARGEST_READING

from .models import Reminder, Schedule
from .recurrence import Period

# Paying these early changes nothing about when they run out.
RENEWALS = (ExpenseCategory.INSURANCE, ExpenseCategory.REGISTRATION_TAX)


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


class DistanceSerializer(serializers.Serializer[Any]):
    entered_value = serializers.DecimalField(
        max_digits=12, decimal_places=1, min_value=Decimal(0), max_value=LARGEST_READING
    )
    entered_unit = serializers.ChoiceField(choices=ReadingUnit.choices)


class IntervalDistanceSerializer(DistanceSerializer):
    entered_value = serializers.DecimalField(
        max_digits=12, decimal_places=1, min_value=Decimal("0.1"), max_value=LARGEST_READING
    )


class SavedWarnDistanceSerializer(serializers.Serializer[Any]):
    entered_value = serializers.DecimalField(
        max_digits=12, decimal_places=1, source="warn_value", help_text="Exactly what was entered."
    )
    entered_unit = serializers.ChoiceField(choices=ReadingUnit.choices, source="warn_unit")


class SavedIntervalDistanceSerializer(serializers.Serializer[Any]):
    entered_value = serializers.DecimalField(
        max_digits=12,
        decimal_places=1,
        source="distance_value",
        help_text="Exactly what was entered.",
    )
    entered_unit = serializers.ChoiceField(choices=ReadingUnit.choices, source="distance_unit")


class RepeatSerializer(serializers.Serializer[Any]):
    """How often it repeats: by time, by distance or by whichever comes first."""

    every = serializers.IntegerField(
        min_value=1, max_value=999, allow_null=True, default=None, help_text="How many periods."
    )
    period = serializers.ChoiceField(choices=Period.choices, allow_null=True, default=None)
    distance = IntervalDistanceSerializer(allow_null=True, default=None)
    fixed = serializers.BooleanField(
        required=False,
        help_text="Count the next one from when this one was due, as renewals do. Otherwise from "
        "when the work was done. Left out, it is true for insurance and registration payments.",
    )

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        if (attrs["every"] is None) != (attrs["period"] is None):
            raise serializers.ValidationError({"every": ["Send every and period together."]})
        if attrs["every"] is None and attrs["distance"] is None:
            raise serializers.ValidationError({"every": ["Say how often it repeats."]})
        return attrs


class SavedRepeatSerializer(serializers.Serializer[Any]):
    every = serializers.IntegerField(allow_null=True)
    period = serializers.SerializerMethodField()
    distance = SavedIntervalDistanceSerializer(allow_null=True)
    fixed = serializers.BooleanField()
    anchor_date = serializers.DateField(
        allow_null=True, help_text="Where the dates of a fixed schedule are counted from."
    )
    paused_at = serializers.DateTimeField(
        allow_null=True, help_text="Since when it warns nobody. Null while it is running."
    )

    @extend_schema_field(serializers.ChoiceField(choices=Period.choices, allow_null=True))
    def get_period(self, schedule: Schedule) -> str | None:
        return schedule.period or None


class LastDoneSerializer(serializers.Serializer[Any]):
    """When the work was last done. The next date and distance follow from it."""

    date = serializers.DateField(help_text="The owner's calendar day.")
    at = serializers.DateTimeField(
        help_text="The moment. After a replacement it tells which odometer the reading means."
    )
    odometer = DistanceSerializer(
        allow_null=True,
        default=None,
        help_text="Leave it out if nobody noted it. The distance then waits, and no older reading "
        "takes its place.",
    )

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        # A device's clock may be a little ahead, and its day another one than here.
        day = timedelta(days=1)
        if attrs["at"] > timezone.now() + day:
            raise serializers.ValidationError({"at": ["This has not happened yet."]})
        if abs(attrs["at"].date() - attrs["date"]) > day:
            raise serializers.ValidationError({"date": ["The day and the moment do not match."]})
        return attrs


class PaymentSerializer(serializers.Serializer[Any]):
    """What the expense form starts with. Nothing here counts as spending."""

    category = serializers.ChoiceField(choices=ExpenseCategory.choices)
    label = serializers.CharField(  # type: ignore[assignment]
        max_length=80, allow_blank=True, default=""
    )
    total_amount = ExactDecimal(
        max_digits=17, decimal_places=3, min_value=Decimal(0), allow_null=True, default=None
    )
    currency = serializers.CharField(
        max_length=3, allow_blank=True, default="", help_text="The garage's, with an amount only."
    )

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        if (attrs["total_amount"] is not None) != bool(attrs["currency"]):
            raise serializers.ValidationError(
                {"currency": ["Supply the currency only with an amount."]}
            )
        return attrs


class SavedPaymentSerializer(serializers.Serializer[Any]):
    category = serializers.ChoiceField(choices=ExpenseCategory.choices, source="payment_category")
    label = serializers.CharField(source="payment_label")  # type: ignore[assignment]
    total_amount = serializers.DecimalField(
        max_digits=17, decimal_places=3, source="payment_amount", allow_null=True
    )
    currency = serializers.CharField(source="payment_currency")


class ReminderSerializer(serializers.ModelSerializer[Reminder]):
    garage_id = serializers.UUIDField(read_only=True)
    vehicle_id = serializers.UUIDField(read_only=True)
    client_id = serializers.UUIDField(read_only=True)
    due_odometer = SavedDueOdometerSerializer(read_only=True, allow_null=True)
    repeat = SavedRepeatSerializer(
        source="schedule",
        read_only=True,
        allow_null=True,
        help_text="Null for something to do once. With a distance here and none due, the distance "
        "waits for a reading.",
    )
    warn_days = serializers.IntegerField(
        read_only=True, allow_null=True, help_text="Null follows the automatic warning."
    )
    warn_distance = SavedWarnDistanceSerializer(read_only=True, allow_null=True)
    payment = SavedPaymentSerializer(
        read_only=True, allow_null=True, help_text="Null for work, which a visit completes."
    )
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
            "repeat",
            "warn_days",
            "warn_distance",
            "payment",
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
    repeat = RepeatSerializer(allow_null=True, default=None)
    last_done = LastDoneSerializer(
        allow_null=True,
        default=None,
        help_text="Only for repeating work, in place of due_date and due_odometer.",
    )
    warn_days = serializers.IntegerField(
        min_value=0,
        max_value=999,
        allow_null=True,
        default=None,
        help_text="How many days ahead it is due soon. Null leaves that to the rules: seven days, "
        "or a tenth of the interval and at most 30 days.",
    )
    warn_distance = DistanceSerializer(
        allow_null=True,
        default=None,
        help_text="The same by distance: 100 km, or a tenth of the interval and at most 500 km.",
    )
    payment = PaymentSerializer(
        allow_null=True, default=None, help_text="For something to pay instead of work to do."
    )

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        repeat, last_done, payment = attrs["repeat"], attrs["last_done"], attrs["payment"]
        if repeat is not None:
            repeat.setdefault("fixed", payment is not None and payment["category"] in RENEWALS)
        by_date, by_distance = attrs["due_date"] is not None, attrs["due_odometer"] is not None
        if last_done is not None and (repeat is None or by_date or by_distance):
            raise serializers.ValidationError(
                {"last_done": ["Send it with repeat, and without a due date or distance."]}
            )
        if repeat is None or last_done is not None:
            return attrs
        if by_date and repeat["every"] is None:
            raise serializers.ValidationError({"due_date": ["It does not repeat by time."]})
        if by_distance and repeat["distance"] is None:
            raise serializers.ValidationError({"due_odometer": ["It does not repeat by distance."]})
        if not by_date and repeat["distance"] is None:
            raise serializers.ValidationError({"due_date": ["Say when it is due next."]})
        return attrs


class NewReminderSerializer(ReminderDetailsSerializer):
    client_id = serializers.UUIDField(
        help_text="A new random UUID for each reminder. Sending it again after a lost answer "
        "returns the reminder it already made."
    )
    vehicle_id = serializers.UUIDField()


class PauseSerializer(serializers.Serializer[Any]):
    paused = serializers.BooleanField(help_text="False resumes it with the same date and distance.")


class SnoozeSerializer(serializers.Serializer[Any]):
    until = serializers.DateField(
        allow_null=True, help_text="The first day with alerts again. Null ends the pause."
    )
