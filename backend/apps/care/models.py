import uuid
from decimal import Decimal
from typing import ClassVar

from django.conf import settings
from django.core.validators import MinValueValidator
from django.db import models
from django.db.models import Q

from apps.garages.models import Garage
from apps.records.models import ReadingUnit
from apps.vehicles.models import Vehicle


def _distance() -> "models.DecimalField[Decimal | None, Decimal | None]":
    return models.DecimalField(
        max_digits=12,
        decimal_places=1,
        null=True,
        blank=True,
        validators=[MinValueValidator(Decimal(0))],
    )


class Reminder(models.Model):
    """Something to do for one vehicle once. Without a date or a distance it is planned work.

    Change it through services. See docs/adr/0036-reminders.md.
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

    # Alerts pause until this day. The date and distance above never move with it.
    snoozed_until = models.DateField(null=True, blank=True)
    completed_at = models.DateTimeField(null=True, blank=True)

    author = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.PROTECT, related_name="reminders"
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
        ]

    def __str__(self) -> str:
        return self.title

    @property
    def due_odometer(self) -> "Reminder | None":
        """The four distance fields as one, for the API. Null when no distance makes it due."""
        return None if self.due_value is None else self
