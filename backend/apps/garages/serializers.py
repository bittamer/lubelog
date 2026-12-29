from typing import Any

from rest_framework import serializers

from .models import Garage, Role


class GarageSerializer(serializers.ModelSerializer[Garage]):
    is_personal = serializers.BooleanField(
        read_only=True, help_text="The garage its owner received on joining."
    )
    role = serializers.ChoiceField(
        choices=Role.choices,
        source="my_role",
        read_only=True,
        help_text="What the signed-in account may do here.",
    )

    class Meta:
        model = Garage
        fields = ("id", "name", "currency", "currency_locked", "is_personal", "role")
        read_only_fields = fields


class GarageListSerializer(serializers.Serializer[Any]):
    personal_garage = GarageSerializer(help_text="The signed-in account's own. Open this first.")
    garages = GarageSerializer(many=True, help_text="Every garage the account belongs to.")


class GarageSettingsSerializer(serializers.ModelSerializer[Garage]):
    class Meta:
        model = Garage
        fields = ("name", "currency")
