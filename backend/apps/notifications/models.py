from typing import ClassVar
from uuid import UUID

from django.conf import settings
from django.core.validators import MaxValueValidator, MinValueValidator
from django.db import models
from django.db.models import Q

from apps.care.due import DueStatus
from apps.vehicles.models import Vehicle

LONGEST_INTERVAL = 365


class MessageLanguage(models.TextChoices):
    ENGLISH = "en"
    INDONESIAN = "id"


class NotificationPreferences(models.Model):
    """What one person wants to hear about. Without a row the defaults below count.

    Change it through services. See docs/adr/0039-notifications.md.
    """

    user = models.OneToOneField(
        settings.AUTH_USER_MODEL,
        primary_key=True,
        on_delete=models.CASCADE,
        related_name="notification_preferences",
    )
    # The count on Care. Only the app uses it.
    count_in_app = models.BooleanField(default=True)
    # Otherwise only the vehicles in VehicleSubscription.
    all_vehicles = models.BooleanField(default=True)

    ntfy_enabled = models.BooleanField(default=False)
    # Whoever knows it can read the messages, so the server makes one that nobody can guess.
    ntfy_topic = models.CharField(max_length=64, blank=True, default="")
    # The app's language and time zone, as the device had them that changed a preference last.
    language = models.CharField(
        max_length=2, choices=MessageLanguage.choices, default=MessageLanguage.ENGLISH
    )
    time_zone = models.CharField(max_length=64, default="UTC")
    # How many attempts in a row did not go through, and when to try again.
    failures = models.PositiveSmallIntegerField(default=0)
    retry_at = models.DateTimeField(null=True, blank=True)

    # Off without a number of days. They count from odometer_from, the day it was chosen.
    odometer_days = models.PositiveSmallIntegerField(
        null=True,
        blank=True,
        validators=[MinValueValidator(1), MaxValueValidator(LONGEST_INTERVAL)],
    )
    odometer_from = models.DateField(null=True, blank=True)
    # The last of those days that has been dealt with, whether or not there was anything to ask.
    odometer_asked = models.DateField(null=True, blank=True)

    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        constraints: ClassVar = [
            models.CheckConstraint(
                condition=Q(ntfy_enabled=False) | ~Q(ntfy_topic=""), name="notifications_has_topic"
            ),
            models.CheckConstraint(
                condition=Q(language__in=MessageLanguage.values),
                name="notifications_known_language",
            ),
            models.CheckConstraint(
                condition=Q(
                    odometer_days__isnull=True, odometer_from__isnull=True, odometer_asked=None
                )
                | Q(
                    odometer_days__range=(1, LONGEST_INTERVAL),
                    odometer_days__isnull=False,
                    odometer_from__isnull=False,
                ),
                name="notifications_whole_odometer_prompt",
            ),
        ]

    def __str__(self) -> str:
        return f"Notifications of {self.user_id}"

    def covers(self, vehicle_id: UUID) -> bool:
        return (
            self.all_vehicles
            or VehicleSubscription.objects.filter(
                user_id=self.user_id, vehicle_id=vehicle_id
            ).exists()
        )


class VehicleSubscription(models.Model):
    """A vehicle somebody wants to hear about while they do not hear about all of them."""

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="vehicle_subscriptions"
    )
    vehicle = models.ForeignKey(Vehicle, on_delete=models.CASCADE, related_name="subscriptions")

    class Meta:
        constraints: ClassVar = [
            models.UniqueConstraint(
                fields=("user", "vehicle"), name="notifications_subscribes_once"
            ),
        ]

    def __str__(self) -> str:
        return f"{self.user_id} follows {self.vehicle_id}"


class ReminderAlert(models.Model):
    """What one person has been told about one occurrence. It keeps a message from going out twice.

    What still has to be sent is never stored. It follows from the reminder as it stands.
    """

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="reminder_alerts"
    )
    vehicle = models.ForeignKey(Vehicle, on_delete=models.CASCADE, related_name="reminder_alerts")
    # No foreign key, because undoing a completion deletes an occurrence that can come back under
    # the same ID.
    reminder_id = models.UUIDField(editable=False)
    # The date and distance it was about. Another target starts again.
    target = models.CharField(max_length=40)
    # The most urgent status announced. Empty when the work has moved out of reach since.
    told = models.CharField(max_length=8, choices=DueStatus.choices, blank=True, default="")
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        constraints: ClassVar = [
            models.UniqueConstraint(
                fields=("user", "reminder_id"), name="notifications_one_alert_per_occurrence"
            ),
            models.CheckConstraint(
                condition=Q(told__in=("", "due_soon", "due", "overdue")),
                name="notifications_known_alert",
            ),
        ]

    def __str__(self) -> str:
        return f"{self.reminder_id} {self.told}"
