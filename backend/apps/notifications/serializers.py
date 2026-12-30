from typing import Any

from rest_framework import serializers

from .models import LONGEST_INTERVAL, MessageLanguage


class NotificationPreferencesSerializer(serializers.Serializer[Any]):
    count_in_app = serializers.BooleanField(
        help_text="Whether the app shows on Care how much needs attention."
    )
    all_vehicles = serializers.BooleanField(
        help_text="Whether every vehicle counts, or only those in vehicle_ids."
    )
    vehicle_ids = serializers.ListField(
        child=serializers.UUIDField(),
        help_text="The chosen vehicles. They are kept while all of them count.",
    )
    odometer_days = serializers.IntegerField(
        allow_null=True, help_text="Ask for a reading after this many days. Null never asks."
    )
    odometer_from = serializers.DateField(
        allow_null=True, help_text="The day that was chosen, which the days count from."
    )
    ntfy_available = serializers.BooleanField(
        help_text="Whether this installation sends messages with ntfy at all."
    )
    ntfy_server = serializers.CharField(help_text="Empty when it does not.")
    ntfy_enabled = serializers.BooleanField()
    ntfy_topic = serializers.CharField(
        help_text="Empty while messages are off. Whoever knows it can read them."
    )
    ntfy_failing = serializers.BooleanField(
        help_text="The last message may not have arrived. The server goes on trying."
    )
    language = serializers.ChoiceField(choices=MessageLanguage.choices)
    time_zone = serializers.CharField(help_text="Where the days of these messages begin.")


class NotificationChangeSerializer(serializers.Serializer[Any]):
    count_in_app = serializers.BooleanField(required=False)
    all_vehicles = serializers.BooleanField(required=False)
    vehicle_ids = serializers.ListField(
        child=serializers.UUIDField(), max_length=500, required=False
    )
    odometer_days = serializers.IntegerField(
        min_value=1,
        max_value=LONGEST_INTERVAL,
        allow_null=True,
        required=False,
        help_text="Another number starts counting today. Null turns it off.",
    )
    ntfy_enabled = serializers.BooleanField(required=False)
    language = serializers.ChoiceField(choices=MessageLanguage.choices, required=False)
    time_zone = serializers.CharField(
        max_length=64,
        required=False,
        help_text="Such as Asia/Jakarta. One this server does not know counts as UTC.",
    )
