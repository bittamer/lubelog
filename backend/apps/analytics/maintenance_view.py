from typing import Any
from uuid import UUID

from django.utils import timezone
from drf_spectacular.utils import extend_schema
from rest_framework import serializers
from rest_framework.exceptions import NotFound
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.records.serializers import ToATenth

from .distance import resolve_zone
from .maintenance import maintenance_stats
from .periods import AnalyticsGranularity, StatsPeriod, resolve_period
from .serializers import DistanceAnalyticsFilterSerializer
from .views import _errors, _garage


class MaintenanceFilterSerializer(DistanceAnalyticsFilterSerializer):
    task = serializers.CharField(
        required=False,
        max_length=200,
        allow_blank=True,
        default="",
        help_text="Exact task, description or tag, ignoring case.",
    )


class MaintenanceTotalsSerializer(serializers.Serializer[Any]):
    visits = serializers.IntegerField()
    unknown = serializers.IntegerField(help_text="Visits with no recorded total.")
    total = serializers.DecimalField(max_digits=28, decimal_places=3, allow_null=True)


class MaintenanceBucketSerializer(MaintenanceTotalsSerializer):
    start = serializers.DateField()
    end = serializers.DateField()


class MaintenanceVehicleSerializer(MaintenanceTotalsSerializer):
    vehicle_id = serializers.UUIDField()
    latest = serializers.UUIDField(help_text="Client ID of the latest matching visit.")
    as_of = serializers.DateField()
    since_days = serializers.IntegerField()
    since_km = ToATenth(allow_null=True)
    through = serializers.DateField(allow_null=True)


class MaintenanceIntervalSerializer(serializers.Serializer[Any]):
    vehicle_id = serializers.UUIDField()
    client_id = serializers.UUIDField()
    occurred_at = serializers.DateTimeField()
    days = serializers.IntegerField(allow_null=True)
    distance_km = ToATenth(allow_null=True)


class MaintenanceAnalyticsSerializer(MaintenanceTotalsSerializer):
    tasks = serializers.ListField(child=serializers.CharField())
    currency = serializers.CharField()
    granularity = serializers.ChoiceField(choices=AnalyticsGranularity.choices, allow_null=True)
    buckets = MaintenanceBucketSerializer(many=True)
    vehicles = MaintenanceVehicleSerializer(many=True)
    history = MaintenanceIntervalSerializer(many=True)


class MaintenanceAnalyticsView(APIView):
    @extend_schema(
        operation_id="get_maintenance_analytics",
        tags=["analytics"],
        description="Whole invoices, intervals and usage since the last matching visit.",
        parameters=[MaintenanceFilterSerializer],
        responses={200: MaintenanceAnalyticsSerializer, **_errors(400, 401, 404)},
    )
    def get(self, request: Request, garage_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        query = MaintenanceFilterSerializer(data=request.query_params)
        query.is_valid(raise_exception=True)
        p = query.validated_data
        vehicles = garage.vehicles.all()
        if vehicle_id := p.get("vehicle_id"):
            vehicles = vehicles.filter(pk=vehicle_id)
            if not vehicles:
                raise NotFound
        elif p["active_only"]:
            vehicles = vehicles.filter(archived_at=None)
        _, zone = resolve_zone(p["time_zone"])
        today = timezone.now().astimezone(zone).date()
        span = resolve_period(
            StatsPeriod(p["period"]), today, custom_start=p.get("start"), custom_end=p.get("end")
        )
        result = maintenance_stats(garage, list(vehicles), span, today, zone, p["task"])
        return Response(MaintenanceAnalyticsSerializer(result).data)
