import hashlib
import json
from typing import Any, ClassVar

from django.conf import settings
from django.db import models

from apps.vehicles.models import Vehicle

INSTALLATION_LIMIT = 40


def fingerprint(vehicle: dict[str, Any]) -> str:
    """Tells whether two legacy documents mean the same vehicle, whichever database held them."""
    named = [str(vehicle.get(name) or "") for name in ("Make", "Model", "Year", "LicensePlate")]
    return hashlib.sha256(json.dumps(named).encode()).hexdigest()


class ImportedVehicle(models.Model):
    """Where an imported vehicle came from. It goes with the vehicle.

    Repeating an import finds the vehicle here. Records and files get their client_id from the
    vehicle's id, which tells them apart without a table of their own. Reminders need one, because
    deleting one leaves nothing behind.
    """

    vehicle = models.OneToOneField(
        Vehicle, primary_key=True, on_delete=models.CASCADE, related_name="legacy_origin"
    )
    # An operator's name for the legacy installation, because the source has none.
    installation = models.CharField(max_length=INSTALLATION_LIMIT)
    legacy_id = models.BigIntegerField()
    fingerprint = models.CharField(max_length=64)
    # Whose vehicle it was there. Null if the source leaves that open.
    author = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        on_delete=models.PROTECT,
        related_name="legacy_vehicles",
    )
    # Of the photo in the source once it was carried over, so that no later import brings back one
    # that its owner removed.
    photo_sha256 = models.CharField(max_length=64, blank=True)
    imported_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints: ClassVar = [
            models.UniqueConstraint(
                fields=("installation", "legacy_id"), name="legacy_vehicle_imported_once"
            ),
        ]

    def __str__(self) -> str:
        return f"Vehicle {self.legacy_id} of {self.installation}"


class ImportedReminder(models.Model):
    """A reminder or plan that an import added. It stays when an owner deletes the reminder, so that
    no later import brings it back, and goes with the vehicle.
    """

    # Derived from the vehicle and the legacy number, as for a record. The reminder has it too.
    client_id = models.UUIDField(primary_key=True)
    vehicle = models.ForeignKey(ImportedVehicle, on_delete=models.CASCADE, related_name="reminders")

    def __str__(self) -> str:
        return f"Reminder {self.client_id}"
