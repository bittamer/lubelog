from typing import Any

from django.db import models
from rest_framework import serializers

from .models import Vehicle

DETAILS = (
    "name",
    "vehicle_class",
    "powertrain",
    "make",
    "model",
    "year",
    "license_plate",
    "vin",
    "fuel_tank_litres",
    "battery_capacity_kwh",
    "notes",
    "purchased_at",
    "purchase_price",
    "purchase_odometer_km",
    "sold_at",
    "sale_price",
    "sale_odometer_km",
)
CURRENCY = "The garage's currency when the price was saved. Empty without a price."


class VehicleSerializer(serializers.ModelSerializer[Vehicle]):
    garage_id = serializers.UUIDField(read_only=True)
    photo_version = serializers.UUIDField(
        read_only=True,
        allow_null=True,
        help_text="Changes with the photo. Null without one, so draw the class silhouette.",
    )
    purchase_currency = serializers.CharField(read_only=True, help_text=CURRENCY)
    sale_currency = serializers.CharField(read_only=True, help_text=CURRENCY)
    archived_at = serializers.DateTimeField(
        read_only=True, allow_null=True, help_text="Null while the vehicle is active."
    )

    class Meta:
        model = Vehicle
        fields = (
            "id",
            "garage_id",
            *DETAILS,
            "purchase_currency",
            "sale_currency",
            "photo_version",
            "archived_at",
            "created_at",
            "updated_at",
        )
        read_only_fields = fields


class VehicleListSerializer(serializers.Serializer[Any]):
    vehicles = VehicleSerializer(many=True, help_text="Oldest first.")


class VehicleDetailsSerializer(serializers.ModelSerializer[Vehicle]):
    notes = serializers.CharField(max_length=5000, required=False, allow_blank=True)

    class Meta:
        model = Vehicle
        fields = DETAILS


class NewVehicleSerializer(VehicleDetailsSerializer):
    submission_id = serializers.UUIDField(
        required=False,
        help_text="A new random UUID for each vehicle. Sending it again after a lost answer "
        "returns the vehicle it already added.",
    )

    class Meta(VehicleDetailsSerializer.Meta):
        fields = (*DETAILS, "submission_id")  # type: ignore[assignment]


class PhotoSize(models.TextChoices):
    FULL = "full"
    THUMBNAIL = "thumbnail"


class PhotoSizeSerializer(serializers.Serializer[Any]):
    size = serializers.ChoiceField(
        choices=PhotoSize.choices,
        default=PhotoSize.FULL,
        help_text="thumbnail is at most 640 pixels on its longest edge.",
    )


class PhotoUploadSerializer(serializers.Serializer[Any]):
    photo = serializers.FileField(
        help_text="JPEG, PNG or WebP, up to 64 megapixels and the installation's attachment_max_mb."
    )
