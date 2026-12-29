import uuid
from decimal import Decimal
from typing import Any, ClassVar

from django.core.validators import MaxValueValidator, MinValueValidator
from django.db import models
from django.db.models import F, Q

from apps.garages.models import Garage

OLDEST_YEAR, LATEST_YEAR = 1885, 2100


class VehicleClass(models.TextChoices):
    CAR = "car"
    MOTORCYCLE = "motorcycle"


class Powertrain(models.TextChoices):
    COMBUSTION = "combustion"
    HYBRID = "hybrid"
    PLUG_IN_HYBRID = "plug_in_hybrid"
    BATTERY_ELECTRIC = "battery_electric"


def photo_path(vehicle: "Vehicle", filename: str) -> str:
    """Nothing the owner typed, including the uploaded file's name, reaches the disk."""
    return f"garages/{vehicle.garage_id}/vehicles/{vehicle.pk}/{uuid.uuid4()}.jpg"


def _amount(**options: Any) -> "models.DecimalField[Decimal | None, Decimal | None]":
    """An optional exact quantity that cannot be negative."""
    return models.DecimalField(
        null=True, blank=True, validators=[MinValueValidator(Decimal(0))], **options
    )


def _not_negative(name: str) -> models.CheckConstraint:
    return models.CheckConstraint(
        condition=Q(**{f"{name}__gte": 0}), name=f"vehicles_{name}_not_negative"
    )


class Vehicle(models.Model):
    """A car or motorcycle in one garage. Change it through services, which check the owner."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    garage = models.ForeignKey(Garage, on_delete=models.PROTECT, related_name="vehicles")
    # Sent by the client, so repeating a request whose answer was lost adds nothing.
    submission_id = models.UUIDField(null=True, blank=True, editable=False)

    name = models.CharField(max_length=80)
    vehicle_class = models.CharField(max_length=10, choices=VehicleClass.choices)
    powertrain = models.CharField(max_length=16, choices=Powertrain.choices)

    make = models.CharField(max_length=60, blank=True)
    model = models.CharField(max_length=60, blank=True)
    year = models.PositiveSmallIntegerField(
        null=True,
        blank=True,
        validators=[MinValueValidator(OLDEST_YEAR), MaxValueValidator(LATEST_YEAR)],
    )
    license_plate = models.CharField(max_length=20, blank=True)
    vin = models.CharField(max_length=32, blank=True)
    fuel_tank_litres = _amount(max_digits=7, decimal_places=2)
    battery_capacity_kwh = _amount(max_digits=7, decimal_places=2)
    notes = models.TextField(blank=True)

    # Three decimals cover every currency a garage can use. Each amount keeps the currency it was
    # saved in, so changing the garage's currency never reinterprets it.
    purchased_at = models.DateField(null=True, blank=True)
    purchase_price = _amount(max_digits=17, decimal_places=3)
    purchase_currency = models.CharField(max_length=3, blank=True, editable=False)
    purchase_odometer_km = models.PositiveIntegerField(null=True, blank=True)
    sold_at = models.DateField(null=True, blank=True)
    sale_price = _amount(max_digits=17, decimal_places=3)
    sale_currency = models.CharField(max_length=3, blank=True, editable=False)
    sale_odometer_km = models.PositiveIntegerField(null=True, blank=True)

    photo = models.FileField(upload_to=photo_path, max_length=200, blank=True, editable=False)
    archived_at = models.DateTimeField(null=True, blank=True, editable=False)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering: ClassVar = ["created_at", "pk"]
        constraints: ClassVar = [
            models.UniqueConstraint(
                fields=("garage", "submission_id"), name="vehicles_one_per_submission"
            ),
            models.CheckConstraint(condition=~Q(name=""), name="vehicles_named"),
            models.CheckConstraint(
                condition=Q(vehicle_class__in=("car", "motorcycle")), name="vehicles_known_class"
            ),
            models.CheckConstraint(
                condition=Q(
                    powertrain__in=("combustion", "hybrid", "plug_in_hybrid", "battery_electric")
                ),
                name="vehicles_known_powertrain",
            ),
            models.CheckConstraint(
                condition=Q(year__range=(OLDEST_YEAR, LATEST_YEAR)), name="vehicles_plausible_year"
            ),
            models.CheckConstraint(
                condition=Q(sold_at__gte=F("purchased_at")), name="vehicles_sold_after_purchase"
            ),
            *(
                _not_negative(name)
                for name in (
                    "fuel_tank_litres",
                    "battery_capacity_kwh",
                    "purchase_price",
                    "purchase_odometer_km",
                    "sale_price",
                    "sale_odometer_km",
                )
            ),
            *(
                models.CheckConstraint(
                    condition=Q(**{f"{deal}_price__isnull": True, f"{deal}_currency": ""})
                    | Q(
                        **{
                            f"{deal}_price__isnull": False,
                            f"{deal}_currency__regex": r"^[A-Z]{3}$",
                        }
                    ),
                    name=f"vehicles_{deal}_price_has_currency",
                )
                for deal in ("purchase", "sale")
            ),
        ]

    def __str__(self) -> str:
        return self.name

    @property
    def is_archived(self) -> bool:
        return self.archived_at is not None

    @property
    def photo_version(self) -> str | None:
        """Changes with the photo, so clients know when to load it again."""
        return self.photo.name.rsplit("/", 1)[-1].removesuffix(".jpg") if self.photo else None
