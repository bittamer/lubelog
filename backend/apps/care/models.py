import uuid
from decimal import Decimal
from typing import ClassVar

from django.conf import settings
from django.core.validators import MinValueValidator
from django.db import models
from django.db.models import Q

from apps.garages.models import Garage
from apps.records.models import ExpenseCategory, ReadingUnit, Record
from apps.vehicles.models import Vehicle

from .recurrence import Mark, Period, Rule


def _distance() -> "models.DecimalField[Decimal | None, Decimal | None]":
    return models.DecimalField(
        max_digits=12,
        decimal_places=1,
        null=True,
        blank=True,
        validators=[MinValueValidator(Decimal(0))],
    )


class Schedule(models.Model):
    """How work repeats. Each reminder of it is one occurrence, and only one is open at a time.

    Everything else, such as the title and the next date, belongs to that reminder. Change it
    through services. See docs/adr/0037-maintenance-schedules.md.
    """

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    vehicle = models.ForeignKey(Vehicle, on_delete=models.PROTECT, related_name="schedules")
    every = models.PositiveSmallIntegerField(null=True, blank=True)
    period = models.CharField(max_length=5, choices=Period.choices, blank=True)
    distance_value = _distance()
    distance_unit = models.CharField(max_length=2, choices=ReadingUnit.choices, blank=True)
    # Whether the next target follows the last one, and not when the work was really done.
    fixed = models.BooleanField(default=False)
    # Where the dates of a fixed schedule are counted from, so that a 31st survives February.
    anchor_date = models.DateField(null=True, blank=True)
    paused_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        constraints: ClassVar = [
            models.CheckConstraint(
                condition=Q(every__isnull=True, period="")
                | Q(every__gte=1, every__isnull=False, period__in=Period.values),
                name="care_schedule_whole_period",
            ),
            models.CheckConstraint(
                condition=Q(distance_value__isnull=True, distance_unit="")
                | Q(
                    distance_value__gt=0,
                    distance_value__isnull=False,
                    distance_unit__in=ReadingUnit.values,
                ),
                name="care_schedule_whole_distance",
            ),
            models.CheckConstraint(
                condition=Q(every__isnull=False) | Q(distance_value__isnull=False),
                name="care_schedule_repeats",
            ),
        ]

    def __str__(self) -> str:
        return f"Schedule {self.pk}"

    @property
    def rule(self) -> Rule:
        return Rule(
            every=self.every,
            period=Period(self.period) if self.period else None,
            distance=self.distance_value,
            unit=ReadingUnit(self.distance_unit) if self.distance_unit else None,
            fixed=self.fixed,
        )

    @property
    def distance(self) -> "Schedule | None":
        """The two distance fields as one, for the API."""
        return None if self.distance_value is None else self


class Reminder(models.Model):
    """Something to do for one vehicle once. Without a date or a distance it is planned work.

    With a schedule it is the next occurrence of repeating work. Change it through services. See
    docs/adr/0036-reminders.md.
    """

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    garage = models.ForeignKey(Garage, on_delete=models.PROTECT, related_name="reminders")
    vehicle = models.ForeignKey(Vehicle, on_delete=models.PROTECT, related_name="reminders")
    # Chosen by the client, so sending it again adds nothing.
    client_id = models.UUIDField(editable=False)
    title = models.CharField(max_length=200)
    notes = models.TextField(blank=True)

    due_date = models.DateField(null=True, blank=True)
    # The number the odometer should show, as it was entered and in kilometres.
    due_value = _distance()
    due_unit = models.CharField(max_length=2, choices=ReadingUnit.choices, blank=True)
    due_km = _distance()
    # When that number was chosen. It tells which odometer it means after a replacement.
    due_set_at = models.DateTimeField(null=True, blank=True)

    schedule = models.ForeignKey(
        Schedule, null=True, blank=True, on_delete=models.SET_NULL, related_name="occurrences"
    )
    # How far ahead it is due soon. Null leaves that to the rules in due.py.
    warn_days = models.PositiveSmallIntegerField(null=True, blank=True)
    warn_value = _distance()
    warn_unit = models.CharField(max_length=2, choices=ReadingUnit.choices, blank=True)

    # What the expense form starts with when this is a payment. It never counts as spending.
    payment_category = models.CharField(
        max_length=20, choices=ExpenseCategory.choices, blank=True, default=""
    )
    payment_label = models.CharField(max_length=80, blank=True, default="")
    payment_amount = models.DecimalField(max_digits=17, decimal_places=3, null=True, blank=True)
    payment_currency = models.CharField(max_length=3, blank=True, default="")

    # Alerts pause until this day. The date and distance above never move with it.
    snoozed_until = models.DateField(null=True, blank=True)
    completed_at = models.DateTimeField(null=True, blank=True)

    # Null if an import could not tell. It is not part of the API.
    author = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, on_delete=models.PROTECT, related_name="reminders"
    )
    version = models.PositiveIntegerField(default=1)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering: ClassVar = ["created_at", "pk"]
        constraints: ClassVar = [
            models.UniqueConstraint(fields=("garage", "client_id"), name="care_one_per_client_id"),
            models.CheckConstraint(condition=~Q(title=""), name="care_reminder_named"),
            models.CheckConstraint(
                condition=Q(
                    due_value__isnull=True, due_unit="", due_km__isnull=True, due_set_at=None
                )
                | Q(
                    due_value__gte=0,
                    due_unit__in=ReadingUnit.values,
                    due_km__gte=0,
                    due_set_at__isnull=False,
                ),
                name="care_reminder_whole_distance",
            ),
            models.CheckConstraint(
                condition=Q(snoozed_until=None)
                | Q(due_date__isnull=False)
                | Q(due_value__isnull=False),
                name="care_only_due_work_snoozes",
            ),
            models.CheckConstraint(
                condition=Q(warn_value__isnull=True, warn_unit="")
                | Q(warn_value__gte=0, warn_value__isnull=False, warn_unit__in=ReadingUnit.values),
                name="care_reminder_whole_warning",
            ),
            models.CheckConstraint(
                condition=Q(
                    payment_category="",
                    payment_label="",
                    payment_amount__isnull=True,
                    payment_currency="",
                )
                | Q(payment_category__in=ExpenseCategory.values)
                & (
                    Q(payment_amount__isnull=True, payment_currency="")
                    | Q(
                        payment_amount__gte=0,
                        payment_amount__isnull=False,
                        payment_currency__regex=r"^[A-Z]{3}$",
                    )
                ),
                name="care_reminder_whole_payment",
            ),
            models.UniqueConstraint(
                fields=("schedule",),
                condition=Q(completed_at=None),
                name="care_one_open_per_schedule",
            ),
        ]

    def __str__(self) -> str:
        return self.title

    @property
    def due_odometer(self) -> "Reminder | None":
        """The four distance fields as one, for the API. Null when no distance makes it due."""
        return None if self.due_value is None else self

    @property
    def warn_distance(self) -> "Reminder | None":
        return None if self.warn_value is None else self

    @property
    def payment(self) -> "Reminder | None":
        """The four payment fields as one, for the API. Null for work."""
        return self if self.payment_category else None

    @property
    def mark(self) -> Mark | None:
        if self.due_value is None or self.due_set_at is None:
            return None
        return Mark(self.due_value, ReadingUnit(self.due_unit), self.due_set_at)


class Outcome(models.TextChoices):
    COMPLETED = "completed"
    ALREADY_DONE = "already_done"
    GONE = "gone"


class Completion(models.Model):
    """One reminder that one record completes. Change it through apps/care/completion.py.

    Several records can name the same occurrence, but only one of them completes it.
    """

    record = models.ForeignKey(Record, on_delete=models.CASCADE, related_name="completions")
    # As the device sent it. The reminder itself may have been deleted.
    occurrence_id = models.UUIDField(editable=False)
    reminder = models.ForeignKey(
        Reminder, null=True, blank=True, on_delete=models.SET_NULL, related_name="completions"
    )
    done_on = models.DateField()
    outcome = models.CharField(max_length=12, choices=Outcome.choices)
    # Whether a next occurrence came of it, and where the schedule's dates counted from before.
    repeated = models.BooleanField(default=False)
    anchor_date = models.DateField(null=True, blank=True)

    class Meta:
        ordering: ClassVar = ["pk"]
        constraints: ClassVar = [
            models.UniqueConstraint(
                fields=("record", "occurrence_id"), name="care_record_names_reminder_once"
            ),
            models.UniqueConstraint(
                fields=("reminder",),
                condition=Q(outcome="completed"),
                name="care_completed_once",
            ),
            models.CheckConstraint(
                condition=Q(outcome__in=Outcome.values), name="care_known_outcome"
            ),
        ]

    def __str__(self) -> str:
        return f"{self.occurrence_id} {self.outcome}"
