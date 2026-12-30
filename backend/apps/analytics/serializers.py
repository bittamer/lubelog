from datetime import date
from typing import Any

from rest_framework import serializers

from apps.records.distance import DistanceProblem
from apps.records.models import MeterChange, ReadingUnit
from apps.records.serializers import ToATenth

from .periods import AnalyticsGranularity, StatsPeriod


class DistanceAnalyticsFilterSerializer(serializers.Serializer[Any]):
    period = serializers.ChoiceField(
        choices=StatsPeriod.choices,
        default=StatsPeriod.LAST_6_MONTHS,
        help_text="Preset period, or custom with start and end.",
    )
    start = serializers.DateField(
        required=False,
        allow_null=True,
        help_text="Inclusive start date (YYYY-MM-DD). Required when period is custom.",
    )
    end = serializers.DateField(
        required=False,
        allow_null=True,
        help_text="Inclusive end date (YYYY-MM-DD). Required when period is custom.",
    )
    vehicle_id = serializers.UUIDField(
        required=False,
        allow_null=True,
        help_text="Limit to one vehicle in this garage.",
    )
    active_only = serializers.BooleanField(
        default=False,
        help_text="Exclude archived vehicles when inspecting all vehicles.",
    )
    time_zone = serializers.CharField(
        default="UTC",
        max_length=64,
        help_text="IANA time zone for calendar dates and buckets, such as Asia/Jakarta.",
    )

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        period = StatsPeriod(attrs["period"])
        start, end = attrs.get("start"), attrs.get("end")
        if period is StatsPeriod.CUSTOM:
            if start is None or end is None:
                raise serializers.ValidationError(
                    {"start": ["Custom period requires both start and end dates."]}
                )
            if start > end:
                raise serializers.ValidationError(
                    {"end": ["End date must be on or after start date."]}
                )
            # Calendar buckets use the following midnight and convert local dates to UTC.
            if start.year == date.min.year or end.year == date.max.year:
                raise serializers.ValidationError(
                    {"period": ["Choose dates between years 2 and 9998."]}
                )
        return attrs


class DistanceBucketSerializer(serializers.Serializer[Any]):
    start = serializers.DateField()
    end = serializers.DateField()
    distance_km = ToATenth(allow_null=True)
    estimated = serializers.BooleanField()
    minimum = serializers.BooleanField()
    has_discontinuity = serializers.BooleanField()


class VehicleDistanceSummarySerializer(serializers.Serializer[Any]):
    vehicle_id = serializers.UUIDField()
    name = serializers.CharField()
    archived = serializers.BooleanField()
    distance_km = ToATenth(allow_null=True)
    estimated = serializers.BooleanField()
    minimum = serializers.BooleanField()
    has_discontinuity = serializers.BooleanField()
    covered_start = serializers.DateField(allow_null=True)
    covered_end = serializers.DateField(allow_null=True)


class DistanceReadingSerializer(serializers.Serializer[Any]):
    client_id = serializers.UUIDField()
    vehicle_id = serializers.UUIDField()
    occurred_at = serializers.DateTimeField()
    entered_value = serializers.DecimalField(max_digits=12, decimal_places=1)
    entered_unit = serializers.ChoiceField(choices=ReadingUnit.choices)
    odometer_km = serializers.DecimalField(max_digits=12, decimal_places=1)
    meter_change = serializers.ChoiceField(choices=MeterChange.choices)
    meter_end_value = serializers.DecimalField(max_digits=12, decimal_places=1, allow_null=True)
    trip_km = ToATenth(allow_null=True)
    distance_km = ToATenth(allow_null=True)
    problem = serializers.ChoiceField(choices=DistanceProblem.choices)
    boundary = serializers.BooleanField(
        help_text="True when outside the period and used to anchor boundary interpolation."
    )


class DistanceAnalyticsSerializer(serializers.Serializer[Any]):
    period = serializers.ChoiceField(choices=StatsPeriod.choices)
    start = serializers.DateField(allow_null=True)
    end = serializers.DateField(allow_null=True)
    time_zone = serializers.CharField()
    granularity = serializers.ChoiceField(choices=AnalyticsGranularity.choices)
    distance_km = ToATenth(allow_null=True)
    estimated = serializers.BooleanField()
    minimum = serializers.BooleanField()
    has_discontinuity = serializers.BooleanField()
    covered_start = serializers.DateField(allow_null=True)
    covered_end = serializers.DateField(allow_null=True)
    buckets = DistanceBucketSerializer(many=True)
    vehicles = VehicleDistanceSummarySerializer(many=True)
    readings = DistanceReadingSerializer(many=True)
